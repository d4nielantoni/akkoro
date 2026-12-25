import Foundation

// Envio de uma versão para a revisão da Apple. É a única parte do app que altera a conta.

/// Por onde as chamadas saem. Os testes trocam por uma Apple de mentira.
struct StoreAPI: Sendable {
    var send: @Sendable (_ method: String, _ path: String, _ body: Data?) async throws -> (status: Int, data: Data)

    static func live(_ credentials: AppleCredentials) -> StoreAPI {
        StoreAPI { method, path, body in
            var request = URLRequest(url: URL(string: "https://api.appstoreconnect.apple.com" + path)!)
            request.httpMethod = method
            request.timeoutInterval = 60
            request.setValue("Bearer \(try AppleStore.token(credentials))", forHTTPHeaderField: "Authorization")
            if let body {
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        }
    }

    /// Devolve o corpo da resposta, ou um erro com o que a Apple explicou.
    @discardableResult
    func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        let data = try body.map { try JSONSerialization.data(withJSONObject: ["data": $0]) }
        let response = try await send(method, path, data)
        let json = (try? JSONSerialization.jsonObject(with: response.data) as? [String: Any]) ?? [:]
        guard (200..<300).contains(response.status) else { throw APIError(status: response.status, body: json) }
        return json
    }

    func list(_ path: String) async throws -> [[String: Any]] {
        try await call("GET", path)["data"] as? [[String: Any]] ?? []
    }
}

struct APIError: LocalizedError {
    let status: Int
    let reasons: [String]

    init(status: Int, body: [String: Any]) {
        self.status = status
        var found: [String] = []
        for error in body["errors"] as? [[String: Any]] ?? [] {
            // Os motivos úteis (captura de tela faltando etc.) vêm dentro de "associatedErrors".
            let inner = ((error["meta"] as? [String: Any])?["associatedErrors"] as? [String: [[String: Any]]])?
                .values.flatMap { $0 } ?? []
            for item in inner.isEmpty ? [error] : inner {
                if let text = item["detail"] as? String ?? item["title"] as? String, !found.contains(text) { found.append(text) }
            }
        }
        reasons = found
    }

    var errorDescription: String? {
        if status == 403 { return tr("This key can't make changes. It needs the Admin or App Manager role.",
                                     "Esta chave não pode alterar nada. Precisa do perfil Administrador ou Gerente de app.") }
        return reasons.isEmpty ? tr("Error", "Erro") + " \(status)" : reasons.joined(separator: "\n")
    }
}

/// Um envio pronto na Apple que ainda não foi mandado para revisão.
struct Candidate: Identifiable, Equatable, Sendable {
    let appID: String
    let platform: String
    let version: String
    let build: String
    let buildID: String
    let versionID: String?     // versão em preparação que será reaproveitada
    let isFirstRelease: Bool   // a primeira versão não tem "O que há de novo"
    let needsEncryptionAnswer: Bool
    var id: String { buildID }

    var platformName: String {
        ["IOS": "iOS", "MAC_OS": "macOS", "TV_OS": "tvOS", "VISION_OS": "visionOS"][platform] ?? platform
    }
}

enum Versions {
    static let live: Set<String> = ["READY_FOR_DISTRIBUTION", "READY_FOR_SALE"]
    /// Enquanto houver uma versão assim, nada novo é enviado (mesma regra do envio manual da Apple).
    static let busy: Set<String> = [
        "WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE",
        "PROCESSING_FOR_APP_STORE", "PROCESSING_FOR_DISTRIBUTION", "ACCEPTED", "READY_FOR_REVIEW",
        "WAITING_FOR_EXPORT_COMPLIANCE", "REJECTED", "METADATA_REJECTED", "DEVELOPER_REJECTED", "INVALID_BINARY",
    ]
    static func state(_ version: [String: Any]) -> String {
        let a = version["attributes"] as? [String: Any]
        return a?["appVersionState"] as? String ?? a?["appStoreState"] as? String ?? ""
    }
    static func string(_ item: [String: Any], _ key: String) -> String {
        (item["attributes"] as? [String: Any])?[key] as? String ?? ""
    }
    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }
}

extension Candidate {
    /// Envios que podem ir para revisão agora, do mais novo ao mais antigo.
    static func pick(appID: String, builds: [String: Any], versions: [[String: Any]]) -> [Candidate] {
        let included = builds["included"] as? [[String: Any]] ?? []
        var result: [Candidate] = []
        var seen: Set<String> = []
        for build in builds["data"] as? [[String: Any]] ?? [] {
            let link = ((build["relationships"] as? [String: Any])?["preReleaseVersion"] as? [String: Any])?["data"] as? [String: Any]
            guard let buildID = build["id"] as? String,
                  let pre = included.first(where: { $0["id"] as? String == link?["id"] as? String }) else { continue }
            let version = Versions.string(pre, "version"), platform = Versions.string(pre, "platform")
            let same = versions.filter { Versions.string($0, "platform") == platform }
            let released = same.filter { Versions.live.contains(Versions.state($0)) }.map { Versions.string($0, "versionString") }
            guard !version.isEmpty, released.allSatisfy({ Versions.isNewer(version, than: $0) }),
                  !same.contains(where: { Versions.busy.contains(Versions.state($0)) }),
                  seen.insert(platform + version).inserted else { continue } // só o envio mais novo de cada versão
            let editable = same.first { Versions.state($0) == "PREPARE_FOR_SUBMISSION" }
            let attributes = build["attributes"] as? [String: Any]
            result.append(Candidate(appID: appID, platform: platform, version: version,
                                    build: attributes?["version"] as? String ?? "", buildID: buildID,
                                    versionID: editable?["id"] as? String, isFirstRelease: released.isEmpty,
                                    needsEncryptionAnswer: !(attributes?["usesNonExemptEncryption"] is Bool)))
        }
        return result.sorted { Versions.isNewer($0.version, than: $1.version) }
    }

    static func load(appID: String, api: StoreAPI) async throws -> [Candidate] {
        let versions = try await api.list("/v1/apps/\(appID)/appStoreVersions?limit=50")
        let builds = try await api.call("GET", "/v1/builds?filter%5Bapp%5D=\(appID)&filter%5BprocessingState%5D=VALID"
            + "&filter%5Bexpired%5D=false&sort=-uploadedDate&limit=10&include=preReleaseVersion")
        return pick(appID: appID, builds: builds, versions: versions)
    }
}

/// Idiomas da página da loja e o "O que há de novo" da versão no ar.
struct StoreListing: Equatable, Sendable {
    var locales: [String]
    var last: [String: String] // por idioma ("pt", "en", …)

    var languages: [String] {
        var seen: Set<String> = []
        return locales.map(Self.language).filter { seen.insert($0).inserted }
    }

    static func language(_ locale: String) -> String { String(locale.prefix(2)) }

    static func load(_ candidate: Candidate, api: StoreAPI) async throws -> StoreListing {
        let versions = try await api.list("/v1/apps/\(candidate.appID)/appStoreVersions?limit=50")
            .filter { Versions.string($0, "platform") == candidate.platform }
        let live = versions.filter { Versions.live.contains(Versions.state($0)) }
            .max { Versions.isNewer(Versions.string($1, "versionString"), than: Versions.string($0, "versionString")) }
        guard let source = candidate.versionID ?? live?["id"] as? String else { return StoreListing(locales: [], last: [:]) }

        func localizations(_ id: String) async throws -> [[String: Any]] {
            try await api.list("/v1/appStoreVersions/\(id)/appStoreVersionLocalizations?limit=50")
        }
        let locales = try await localizations(source).map { Versions.string($0, "locale") }.sorted()
        var last: [String: String] = [:]
        if let id = live?["id"] as? String {
            for item in try await localizations(id) {
                let text = Versions.string(item, "whatsNew")
                if !text.isEmpty { last[language(Versions.string(item, "locale"))] = text }
            }
        }
        return StoreListing(locales: locales, last: last)
    }
}

enum SubmitStep: Int, CaseIterable, Sendable {
    case check, version, message, submit

    var label: String {
        switch self {
        case .check: tr("Checking", "Conferindo")
        case .version: tr("Preparing the version", "Preparando a versão")
        case .message: tr("Writing what's new", "Escrevendo as novidades")
        case .submit: tr("Sending to review", "Enviando para revisão")
        }
    }
}

enum Submission {
    /// Pode ser repetido depois de uma falha: reaproveita o que já foi criado.
    static func run(_ candidate: Candidate, notes: [String: String], automatic: Bool, api: StoreAPI,
                    progress: @Sendable (SubmitStep) async -> Void = { _ in }) async throws {
        await progress(.check)
        // Algo pode ter mudado desde que a tela abriu (outra pessoa ou um robô pode ter enviado).
        let versions = try await api.list("/v1/apps/\(candidate.appID)/appStoreVersions?limit=50")
            .filter { Versions.string($0, "platform") == candidate.platform }
        if let busy = versions.first(where: { Versions.busy.contains(Versions.state($0)) }) {
            throw StoreError(tr("Version \(Versions.string(busy, "versionString")) is already with Apple. Nothing was sent.",
                                "A versão \(Versions.string(busy, "versionString")) já está com a Apple. Nada foi enviado."))
        }

        await progress(.version)
        let release = automatic ? "AFTER_APPROVAL" : "MANUAL"
        let versionID: String
        if let editable = versions.first(where: { Versions.state($0) == "PREPARE_FOR_SUBMISSION" })?["id"] as? String {
            versionID = editable
            try await api.call("PATCH", "/v1/appStoreVersions/\(editable)",
                               ["type": "appStoreVersions", "id": editable,
                                "attributes": ["versionString": candidate.version, "releaseType": release]])
            try await api.call("PATCH", "/v1/appStoreVersions/\(editable)/relationships/build",
                               ["type": "builds", "id": candidate.buildID])
        } else {
            let created = try await api.call("POST", "/v1/appStoreVersions", [
                "type": "appStoreVersions",
                "attributes": ["platform": candidate.platform, "versionString": candidate.version, "releaseType": release],
                "relationships": ["app": ["data": ["type": "apps", "id": candidate.appID]],
                                  "build": ["data": ["type": "builds", "id": candidate.buildID]]],
            ])
            guard let id = (created["data"] as? [String: Any])?["id"] as? String else {
                throw StoreError(tr("Apple didn't return the new version.", "A Apple não devolveu a versão criada."))
            }
            versionID = id
        }

        if !candidate.isFirstRelease {
            await progress(.message)
            for item in try await api.list("/v1/appStoreVersions/\(versionID)/appStoreVersionLocalizations?limit=50") {
                let locale = Versions.string(item, "locale")
                guard let id = item["id"] as? String else { continue }
                guard let text = notes[StoreListing.language(locale)]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                    throw StoreError(tr("There's no message for \(locale). Nothing was sent to review.",
                                        "Falta o texto para \(locale). Nada foi enviado para revisão."))
                }
                try await api.call("PATCH", "/v1/appStoreVersionLocalizations/\(id)",
                                   ["type": "appStoreVersionLocalizations", "id": id, "attributes": ["whatsNew": text]])
            }
        }

        await progress(.submit)
        // Um envio aberto e não mandado precisa ser reaproveitado: a Apple recusa um segundo.
        let open = try await api.list("/v1/reviewSubmissions?filter%5Bapp%5D=\(candidate.appID)"
            + "&filter%5Bplatform%5D=\(candidate.platform)&filter%5Bstate%5D=READY_FOR_REVIEW&limit=1")
        var submissionID = open.first?["id"] as? String
        if submissionID == nil {
            let created = try await api.call("POST", "/v1/reviewSubmissions", [
                "type": "reviewSubmissions", "attributes": ["platform": candidate.platform],
                "relationships": ["app": ["data": ["type": "apps", "id": candidate.appID]]],
            ])
            submissionID = (created["data"] as? [String: Any])?["id"] as? String
        }
        guard let submissionID else { throw StoreError(tr("Apple didn't open a submission.", "A Apple não abriu o envio.")) }

        var itemError: APIError?
        do {
            try await api.call("POST", "/v1/reviewSubmissionItems", [
                "type": "reviewSubmissionItems",
                "relationships": ["reviewSubmission": ["data": ["type": "reviewSubmissions", "id": submissionID]],
                                  "appStoreVersion": ["data": ["type": "appStoreVersions", "id": versionID]]],
            ])
        } catch let error as APIError where error.status == 409 {
            itemError = error // já estava no envio, ou falta algo na versão
        }
        do {
            try await api.call("PATCH", "/v1/reviewSubmissions/\(submissionID)",
                               ["type": "reviewSubmissions", "id": submissionID, "attributes": ["submitted": true]])
        } catch {
            throw itemError ?? error
        }
    }
}
