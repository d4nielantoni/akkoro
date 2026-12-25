import AppKit

/// A cor do ícone na barra de menu. Havendo mais de um motivo, vale o primeiro da lista.
enum Signal: Equatable {
    case rejected   // vermelho: a Apple recusou uma versão ou o robô falhou
    case update     // azul: há uma versão nova do Akkoro
    case approved   // verde: acabou de ser aprovado; some quando o painel é aberto
    case reviewing  // laranja: há versão na fila ou em análise
    case calm       // neutro

    static func current(apps: [StoreApp], hasUpdate: Bool, news: Set<String>, robotFailed: Bool = false) -> Signal {
        if robotFailed || apps.contains(where: { $0.status == .rejected }) { return .rejected }
        if hasUpdate { return .update }
        if apps.contains(where: { news.contains($0.id) }) { return .approved }
        if apps.contains(where: { $0.status == .inReview || $0.status == .waiting }) { return .reviewing }
        return .calm
    }

    var color: NSColor? {
        switch self {
        case .rejected: .systemRed
        case .update: .systemBlue
        case .approved: .systemGreen
        case .reviewing: .systemOrange
        case .calm: nil
        }
    }

    /// Texto que aparece ao parar o mouse sobre o ícone.
    static func summary(apps: [StoreApp], update: String?, news: Set<String>) -> String {
        var lines = update.map { [tr("Akkoro \($0) is available", "Akkoro \($0) disponível")] } ?? []
        lines += apps.filter { $0.status == .rejected || $0.status == .approved
                               || $0.status == .inReview || $0.status == .waiting || news.contains($0.id) }
            .map { "\($0.name): \($0.status.label.lowercased())" }
        return lines.isEmpty ? tr("Akkoro: all good", "Akkoro: tudo certo") : lines.joined(separator: "\n")
    }
}

/// Descobre quais apps foram aprovados desde a última vez que o app olhou.
enum Approvals {
    private static let good: Set<Status> = [.approved, .releasing, .live]

    /// `known` guarda "versão|status" de cada app. Na primeira vez nada é novidade.
    static func update(apps: [StoreApp], known: inout [String: String], news: inout Set<String>) {
        for app in apps {
            let now = "\(app.version)|\(app.status.rawValue)"
            if let before = known[app.id], before != now {
                let parts = before.split(separator: "|")
                let wasGood = parts.last.flatMap { Int($0) }.flatMap(Status.init(rawValue:)).map(good.contains) ?? false
                if !good.contains(app.status) {
                    news.remove(app.id)
                } else if !wasGood || parts.first.map(String.init) != app.version {
                    news.insert(app.id)
                }
            }
            known[app.id] = now
        }
    }
}
