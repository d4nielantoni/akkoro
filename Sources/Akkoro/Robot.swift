import Foundation

// Acompanha um robô de lançamento instalado neste Mac: lê o registro dele, manda rodar e pausa.
// O robô continua sendo quem monta e envia; o app não lê as chaves dele.

struct RobotApp: Identifiable, Equatable, Sendable {
    enum Outcome: Sendable { case idle, waiting, building, sent, failed }
    let name: String
    var version = ""
    var time = ""          // "AAAA-MM-DD HH:MM:SS" da última conferência
    var outcome = Outcome.idle
    var storeState: String? // o estado que a Apple informou, quando a espera é por ela
    var lines: [String] = [] // o que o robô escreveu na última vez
    var id: String { name }
}

struct Robot: Sendable {
    var folder = URL.homeDirectory.appending(path: ".app-release-robot")
    var log = URL.homeDirectory.appending(path: "Library/Logs/app-release-robot.log")
    var agents = URL.homeDirectory.appending(path: "Library/LaunchAgents")

    var installed: Bool { FileManager.default.fileExists(atPath: folder.appending(path: "run.sh").path) }
    var running: Bool { FileManager.default.fileExists(atPath: folder.appending(path: ".lock").path) }
    var paused: Bool { FileManager.default.fileExists(atPath: folder.appending(path: "PAUSED").path) }

    func setPaused(_ on: Bool) throws {
        let flag = folder.appending(path: "PAUSED")
        if on { try Data().write(to: flag) } else if paused { try FileManager.default.removeItem(at: flag) }
    }

    /// O agendamento do macOS que roda o robô: nome e de quanto em quanto tempo.
    var schedule: (label: String, every: TimeInterval?)? {
        let script = folder.appending(path: "run.sh").path
        for file in (try? FileManager.default.contentsOfDirectory(at: agents, includingPropertiesForKeys: nil)) ?? [] {
            guard let data = try? Data(contentsOf: file),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  (plist["ProgramArguments"] as? [String])?.contains(script) == true,
                  let label = plist["Label"] as? String else { continue }
            return (label, plist["StartInterval"] as? TimeInterval)
        }
        return nil
    }

    var runCommand: [String]? {
        schedule.map { ["/bin/launchctl", "kickstart", "gui/\(getuid())/\($0.label)"] }
    }

    func runNow() throws {
        guard let command = runCommand else {
            throw StoreError(tr("The robot has no schedule on this Mac.", "O robô não tem agendamento neste Mac."))
        }
        let process = Process()
        process.executableURL = URL(filePath: command[0])
        process.arguments = Array(command.dropFirst())
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw StoreError(tr("macOS didn't start the robot.", "O macOS não iniciou o robô."))
        }
    }

    func apps() -> [RobotApp] {
        guard let handle = try? FileHandle(forReadingFrom: log) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 200_000 ? size - 200_000 : 0) // só o fim do registro
        return Robot.parse(String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self))
    }

    /// Cada app começa com "data hora Nome: {estado}"; as linhas seguintes são dele.
    static func parse(_ text: String) -> [RobotApp] {
        var found: [String: RobotApp] = [:]
        var order: [String] = []
        var current: String?
        for raw in text.split(separator: "\n").map(String.init) {
            if let header = raw.firstMatch(of: #/^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) (.+?): (\{.*\})$/#) {
                let name = String(header.2)
                let json = (try? JSONSerialization.jsonObject(with: Data(header.3.utf8))) as? [String: Any] ?? [:]
                if !order.contains(name) { order.append(name) }
                var app = RobotApp(name: name, version: json["version"] as? String ?? "", time: String(header.1))
                if let error = json["error"] as? String {
                    app.outcome = .failed
                    app.lines = [error]
                }
                found[name] = app
                current = name
                continue
            }
            guard let name = current, var app = found[name] else { continue }
            let line: String
            if let inner = raw.firstMatch(of: #/^\s+\[[\w-]+\] (.*)$/#) {
                line = String(inner.1)
            } else if let own = raw.firstMatch(of: #/^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d (.*)$/#), own.1.hasPrefix(name) {
                line = String(own.1.dropFirst(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            } else if raw.contains("git fetch failed") || raw.contains("snapshot failed") {
                line = raw
            } else {
                continue
            }
            app.lines.append(line)
            if line.contains("waits for it"), let match = line.firstMatch(of: #/ is ([A-Z_]+)\./#) { app.storeState = String(match.1) }
            let outcome: RobotApp.Outcome? =
                if line.contains("RESULT: OK") { .sent }
                else if line.contains("RESULT: FAIL") || line.contains("gave up") || line.contains("failed")
                            || line.contains(#/^\w*Error\b/#) { .failed }
                else if line.contains("asking Claude to build") { .building }
                else if line.contains("submitted") || line.contains(#/sent .* to production review/#) { .sent }
                else if line.contains("waits for it") || line.contains("waiting for the stores") { .waiting }
                else { nil }
            // Uma falha não é apagada por uma linha boa depois (ex.: Apple falhou, Google enviou).
            if let outcome, app.outcome != .failed || line.contains("RESULT: OK") { app.outcome = outcome }
            found[name] = app
        }
        return order.compactMap { found[$0] }
    }
}
