import SwiftUI

/// Ordem = urgência: quanto menor, mais importante mostrar.
enum Status: Int, Comparable {
    case rejected, approved, inReview, waiting, releasing, draft, live

    static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }

    /// Traduz o `appVersionState` da Apple.
    init?(appVersionState: String) {
        switch appVersionState {
        case "REJECTED", "METADATA_REJECTED", "INVALID_BINARY": self = .rejected
        case "PENDING_DEVELOPER_RELEASE": self = .approved
        case "IN_REVIEW": self = .inReview
        case "WAITING_FOR_REVIEW", "WAITING_FOR_EXPORT_COMPLIANCE": self = .waiting
        case "ACCEPTED", "PENDING_APPLE_RELEASE", "PROCESSING_FOR_DISTRIBUTION": self = .releasing
        case "PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "DEVELOPER_REJECTED": self = .draft
        case "READY_FOR_DISTRIBUTION": self = .live
        default: return nil // versões substituídas e estados desconhecidos ficam de fora
        }
    }

    var label: String {
        switch self {
        case .rejected: tr("Rejected", "Recusado")
        case .approved: tr("Approved", "Aprovado")
        case .inReview: tr("In review", "Em análise")
        case .waiting: tr("Waiting for review", "Aguardando análise")
        case .releasing: tr("Releasing", "Liberando")
        case .draft: tr("Draft", "Rascunho")
        case .live: tr("Live", "No ar")
        }
    }

    /// Todo status tem cor, símbolo e texto.
    var symbol: String {
        switch self {
        case .rejected: "xmark"
        case .approved, .releasing: "checkmark"
        case .inReview: "eye"
        case .waiting: "clock"
        case .draft: "pencil"
        case .live: "circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .rejected: .red
        case .approved, .releasing, .live: .green
        case .inReview, .waiting: .orange
        case .draft: .secondary
        }
    }

    var nextStep: String {
        switch self {
        case .rejected: tr("Apple rejected this version. Read the reason, fix it and submit again.", "A Apple recusou a versão. Leia o motivo, corrija e envie de novo.")
        case .approved: tr("The version was approved and is waiting for you to release it.", "A versão foi aprovada e espera você publicar.")
        case .inReview: tr("Nothing to do now. Apple is reviewing it.", "Nada a fazer agora. A Apple está analisando.")
        case .waiting: tr("Nothing to do now. The version is in Apple's review queue.", "Nada a fazer agora. A versão está na fila de análise da Apple.")
        case .releasing: tr("Nothing to do now. Apple is putting the version on the store.", "Nada a fazer agora. A Apple está colocando a versão na loja.")
        case .draft: tr("This version hasn't been submitted for review yet.", "A versão ainda não foi enviada para análise.")
        case .live: tr("All good. This version is on the store.", "Tudo certo. Esta versão está na loja.")
        }
    }

    var needsYou: Bool { self == .rejected || self == .approved }
}

struct StoreApp: Identifiable {
    let id: String
    let fullName: String
    let version: String
    let status: Status
    let versionDate: Date? // quando a versão foi criada
    var ready: [Candidate] = [] // envios prontos para mandar para revisão

    /// "Nome: subtítulo da loja" vira "Nome".
    var name: String {
        fullName.components(separatedBy: CharacterSet(charactersIn: ":–—")).first?
            .trimmingCharacters(in: .whitespaces) ?? fullName
    }

    var needsYou: Bool { status.needsYou || !ready.isEmpty }

    var color: Color {
        let palette: [Color] = [.orange, .purple, .teal, .indigo, .pink, .blue]
        return palette[id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % palette.count]
    }

    var note: String {
        if let next = ready.first { return tr("\(next.version) ready to submit", "\(next.version) pronta para enviar") }
        let number = tr("version \(version)", "versão \(version)")
        guard let versionDate else { return number }
        let format = RelativeDateTimeFormatter()
        format.locale = appLocale
        return "\(number), \(format.localizedString(for: versionDate, relativeTo: Date()))"
    }
}

struct Review: Identifiable {
    let id: String
    let app: String
    let score: Int
    let title: String
    let text: String
    let date: Date?
}

/// Os dados que o painel e o ícone mostram.
@MainActor
final class StoreData: ObservableObject {
    static let shared = StoreData()

    @Published var connected = false
    @Published var apps: [StoreApp] = []
    @Published var reviews: [Review] = []
    @Published var sales: [SalesDay] = []
    @Published var salesError: String?
    @Published var needsVendor = false
    @Published var rates = Rates.cached
    @Published var release: AppRelease?
    /// Aprovações ainda não vistas; some quando o painel é aberto.
    @Published var news = Set(UserDefaults.standard.stringArray(forKey: "news") ?? []) {
        didSet { UserDefaults.standard.set(Array(news), forKey: "news") }
    }
    @Published var updatedAt: Date?
    @Published var error: String?
    @Published var loading = false

    private var generation = 0
    private var vendor = UserDefaults.standard.string(forKey: Vendor.key) ?? ""

    /// Chamado quando as preferências mudam: número completo (ou apagado) busca tudo de novo.
    func vendorChanged() {
        let now = UserDefaults.standard.string(forKey: Vendor.key) ?? ""
        guard now != vendor, now.isEmpty || Clipboard.vendorNumber(now) != nil else { return }
        vendor = now
        needsVendor = now.isEmpty
        (sales, salesError) = ([], nil)
        refresh()
    }

    func refresh() {
        guard let credentials = Vault.load(AppleCredentials.self, from: "apple") else {
            generation += 1 // descarta uma busca que ainda esteja em andamento
            (connected, apps, reviews, updatedAt, error, loading) = (false, [], [], nil, nil, false)
            (sales, salesError) = ([], nil)
            if !Vault.exists("apple") {
                news = []
                UserDefaults.standard.removeObject(forKey: "known")
            }
            if Vault.exists("apple") {
                connected = true
                error = tr("Couldn't read the key from the Mac Keychain. Allow access and refresh.", "Não consegui ler a chave no Chaves do Mac. Permita o acesso e atualize.")
            }
            return
        }
        connected = true
        loading = true
        needsVendor = Vendor.number(credentials).isEmpty
        generation += 1
        let current = generation
        Task {
            do {
                let result = try await Self.fetch(credentials, previous: apps)
                guard current == generation else { return }
                var known = UserDefaults.standard.dictionary(forKey: "known") as? [String: String] ?? [:]
                var fresh = news
                Approvals.update(apps: result.apps, known: &known, news: &fresh)
                UserDefaults.standard.set(known, forKey: "known")
                news = fresh
                (apps, reviews, updatedAt, error) = (result.apps, result.reviews, Date(), result.warning)
                rates = await Rates.load()
                // Vendas vêm depois, para o status aparecer logo.
                let vendor = Vendor.number(credentials)
                needsVendor = vendor.isEmpty
                if !vendor.isEmpty {
                    do {
                        let days = try await SalesReports.shared.last30(
                            vendorNumber: vendor, appBySKU: result.appBySKU, token: AppleStore.token(credentials))
                        guard current == generation else { return }
                        (sales, salesError) = (days, nil)
                    } catch {
                        guard current == generation else { return }
                        salesError = error.localizedDescription
                    }
                }
            } catch {
                guard current == generation else { return }
                self.error = error.localizedDescription // mantém os últimos dados na tela
            }
            loading = false
        }
    }

    func checkForUpdate() {
        Task { release = await AppRelease.newer() }
    }

    func refreshIfStale() {
        if !loading, updatedAt.map({ Date().timeIntervalSince($0) > 120 }) ?? true { refresh() }
    }

    nonisolated static func fetch(_ credentials: AppleCredentials, previous: [StoreApp] = []) async throws
        -> (apps: [StoreApp], reviews: [Review], appBySKU: [String: String], warning: String?) {
        let token = try AppleStore.token(credentials)
        let dates = ISO8601DateFormatter()
        var apps: [StoreApp] = []
        var reviews: [Review] = []
        var appBySKU: [String: String] = [:]
        var warning: String? // a falha de um app não derruba os outros

        for item in try await AppleStore.list("/v1/apps?limit=200", token) {
            guard let id = item["id"] as? String,
                  let name = (item["attributes"] as? [String: Any])?["name"] as? String else { continue }

            if let sku = (item["attributes"] as? [String: Any])?["sku"] as? String { appBySKU[sku] = id }

            // Para cada plataforma vale a versão mais nova; entre elas, a mais urgente.
            var newest: [String: (status: Status, version: String, date: Date?)] = [:]
            let versions: [[String: Any]]
            do {
                versions = try await AppleStore.list("/v1/apps/\(id)/appStoreVersions?limit=50", token)
            } catch {
                warning = tr("Status of \(name)", "Status de \(name)") + ": " + error.localizedDescription
                if let old = previous.first(where: { $0.id == id }) { apps.append(old) }
                continue
            }
            for version in versions {
                guard let a = version["attributes"] as? [String: Any],
                      let status = (a["appVersionState"] as? String).flatMap(Status.init(appVersionState:)),
                      let number = a["versionString"] as? String else { continue }
                let platform = a["platform"] as? String ?? ""
                let date = (a["createdDate"] as? String).flatMap(dates.date(from:))
                if newest[platform].map({ (date ?? .distantPast) > ($0.date ?? .distantPast) }) ?? true {
                    newest[platform] = (status, number, date)
                }
            }
            // Empate no status: vale a mais recente e depois o nome da plataforma.
            let chosen = newest.sorted {
                ($0.value.status.rawValue, $1.value.date ?? .distantPast, $0.key)
                    < ($1.value.status.rawValue, $0.value.date ?? .distantPast, $1.key)
            }.first?.value
            var app = StoreApp(id: id, fullName: name, version: chosen?.version ?? "—",
                               status: chosen?.status ?? .draft, versionDate: chosen?.date)
            do {
                app.ready = try await Candidate.load(appID: id, api: .live(credentials))
            } catch {
                warning = tr("Builds of \(app.name)", "Envios de \(app.name)") + ": " + error.localizedDescription
            }
            apps.append(app)

            var latest: [[String: Any]] = []
            do {
                latest = try await AppleStore.list("/v1/apps/\(id)/customerReviews?limit=5&sort=-createdDate", token)
            } catch {
                warning = tr("Reviews of \(app.name)", "Avaliações de \(app.name)") + ": " + error.localizedDescription
            }
            for review in latest {
                guard let reviewID = review["id"] as? String, let a = review["attributes"] as? [String: Any] else { continue }
                reviews.append(Review(id: reviewID, app: app.name, score: a["rating"] as? Int ?? 0,
                                      title: a["title"] as? String ?? "", text: a["body"] as? String ?? "",
                                      date: (a["createdDate"] as? String).flatMap(dates.date(from:))))
            }
        }
        apps.sort { ($0.status, $0.name) < ($1.status, $1.name) }
        reviews.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return (apps, reviews, appBySKU, warning)
    }
}
