import AppKit
import SwiftUI

/// Aba do painel com o robô de lançamento.
struct RobotView: View {
    var robot = Robot()

    @State private var apps: [RobotApp] = []
    @State private var running = false
    @State private var paused = false
    @State private var confirming = false
    @State private var open: String?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            state
            if apps.isEmpty { box { Text(tr("The robot hasn't written anything yet.", "O robô ainda não registrou nada.")) } }
            ForEach(apps) { app in row(app) }
            Button(tr("Open the full log", "Abrir o registro completo")) { NSWorkspace.shared.open(robot.log) }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .padding(.top, 4)
        }
        .task {
            while !Task.isCancelled {
                reload()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var state: some View {
        box {
            HStack(spacing: 8) {
                if running { ProgressView().controlSize(.small) }
                else { Circle().fill(paused ? Color.orange : .green).frame(width: 8, height: 8) }
                VStack(alignment: .leading) {
                    Text(running ? tr("Running now", "Rodando agora") : paused ? tr("Paused", "Pausado") : tr("Scheduled", "Agendado"))
                        .fontWeight(.semibold)
                    if let last = apps.map(\.time).max() {
                        Text(tr("Last check", "Última conferência") + " " + when(last)).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(.red) }
            if confirming {
                Text(tr("It may build your apps and send them to the stores.", "Ele pode montar os seus apps e enviar para as lojas."))
                    .font(.system(size: 11))
                HStack {
                    Button(tr("Cancel", "Cancelar")) { confirming = false }
                    Spacer()
                    Button(tr("Run", "Rodar")) {
                        confirming = false
                        act { try robot.runNow() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                HStack {
                    Button(tr("Run now", "Rodar agora")) { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(running || paused)
                    Spacer()
                    Button(paused ? tr("Resume", "Retomar") : tr("Pause", "Pausar")) { act { try robot.setPaused(!paused) } }
                }
            }
        }
    }

    private func row(_ app: RobotApp) -> some View {
        let (label, symbol, color): (String, String, Color) = switch app.outcome {
        case .idle: (tr("Up to date", "Em dia"), "checkmark.circle", .secondary)
        case .waiting:
            // Com o estado da loja, usa o mesmo nome do resto do app; sem ele, o envio ainda está sendo processado.
            if let status = app.storeState.flatMap(Status.init(appVersionState:)) { (status.label, status.symbol, status.color) }
            else { (tr("Processing", "Processando"), "clock", .orange) }
        case .building: running ? (tr("Building", "Montando"), "hammer", .blue)
                                : (tr("Interrupted", "Interrompido"), "exclamationmark.triangle", .orange)
        case .sent: (tr("Sent", "Enviado"), "paperplane.fill", .green)
        case .failed: (tr("Failed", "Falhou"), "xmark.circle.fill", .red)
        }
        return box {
            Button { open = open == app.id ? nil : app.id } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(app.name).fontWeight(.semibold)
                        Text(tr("version \(app.version)", "versão \(app.version)")).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Label(label, systemImage: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
                    Image(systemName: open == app.id ? "chevron.down" : "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open == app.id {
                Text(app.lines.suffix(8).joined(separator: "\n"))
                    .font(.system(size: 10)).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    private func box<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.secondary.opacity(0.1)))
    }

    private func when(_ stamp: String) -> String {
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = reader.date(from: stamp) else { return stamp }
        return date.formatted(Date.RelativeFormatStyle(locale: appLocale))
    }

    private func act(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = error.localizedDescription }
        reload()
    }

    private func reload() {
        apps = robot.apps()
        running = robot.running
        paused = robot.paused
    }
}

/// Cabeça de robô, no mesmo peso dos outros ícones das abas.
enum RobotIcon {
    static var image: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let head = NSBezierPath(roundedRect: NSRect(x: 2.75, y: 1, width: 12.5, height: 10), xRadius: 3, yRadius: 3)
            head.lineWidth = 1.6
            head.stroke()
            NSBezierPath(ovalIn: NSRect(x: 5.6, y: 5, width: 2.4, height: 2.4)).fill()  // olhos
            NSBezierPath(ovalIn: NSRect(x: 10, y: 5, width: 2.4, height: 2.4)).fill()
            NSBezierPath(rect: NSRect(x: 8.25, y: 11, width: 1.5, height: 2.5)).fill()   // antena
            NSBezierPath(ovalIn: NSRect(x: 7.6, y: 12.8, width: 2.8, height: 2.8)).fill()
            NSBezierPath(roundedRect: NSRect(x: 0.2, y: 4, width: 1.5, height: 4), xRadius: 0.7, yRadius: 0.7).fill() // orelhas
            NSBezierPath(roundedRect: NSRect(x: 16.3, y: 4, width: 1.5, height: 4), xRadius: 0.7, yRadius: 0.7).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
