import CryptoKit
import Foundation
import Security

// Teste de conexão com as duas lojas. Só faz leitura, e as chaves ficam no
// Chaves (Keychain) deste Mac. Nada passa por servidor nosso.

// MARK: - Guardar no Chaves

enum Vault {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.danielantoni.akkoro",
         kSecAttrAccount as String: account]
    }

    static func save<T: Encodable>(_ value: T, as account: String) throws {
        let data = try JSONEncoder().encode(value)
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData as String] = data
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw StoreError(tr("Couldn't save to the Keychain (\(status)).", "Não foi possível guardar no Chaves (\(status)).")) }
    }

    static func load<T: Decodable>(_ type: T.Type, from account: String) -> T? {
        var item = query(account)
        item[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Existe mas não pôde ser lido é diferente de não haver nada guardado.
    static func exists(_ account: String) -> Bool {
        var item = query(account)
        item[kSecReturnAttributes as String] = true
        var result: AnyObject?
        return SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess
    }

    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// O número de fornecedor não é segredo, então pode ficar nas preferências.
enum Vendor {
    static let key = "vendorNumber"
    static func number(_ c: AppleCredentials) -> String {
        let saved = UserDefaults.standard.string(forKey: key) ?? ""
        return (saved.isEmpty ? c.vendorNumber : saved).filter(\.isNumber)
    }
}

struct AppleCredentials: Codable {
    var issuerID: String
    var keyID: String
    var vendorNumber: String
    var privateKey: String // conteúdo do arquivo .p8
}

struct GoogleCredentials: Codable {
    var clientEmail: String
    var privateKey: String
    var bucket: String // pubsite_prod_rev_…, opcional

    /// Lê o arquivo .json da conta de serviço.
    static func read(_ data: Data) throws -> (email: String, key: String) {
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard json?["type"] as? String == "service_account",
              let email = json?["client_email"] as? String,
              let key = json?["private_key"] as? String
        else { throw StoreError(tr("This file isn't a Google service account.", "Este arquivo não é uma conta de serviço do Google.")) }
        return (email, key)
    }
}

// MARK: - Resultado do teste

struct Check: Identifiable {
    let id = UUID()
    let title: String
    let ok: Bool
    let detail: String
}

struct StoreError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

private func unsignedJWT(header: [String: String], claims: [String: Any]) throws -> String {
    let h = try JSONSerialization.data(withJSONObject: header)
    let c = try JSONSerialization.data(withJSONObject: claims)
    return base64URL(h) + "." + base64URL(c)
}

private func send(_ request: URLRequest) async throws -> (status: Int, data: Data) {
    var request = request
    request.timeoutInterval = 30
    let (data, response) = try await URLSession.shared.data(for: request)
    return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
}

private func object(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

/// A mensagem de erro que a própria loja mandou.
private func reason(_ status: Int, _ data: Data) -> String {
    let body = object(data)
    let apple = (body["errors"] as? [[String: Any]])?.first.flatMap { $0["detail"] as? String ?? $0["title"] as? String }
    let google = (body["error"] as? [String: Any])?["message"] as? String
    let token = body["error_description"] as? String
    return tr("Error", "Erro") + " \(status): \(apple ?? google ?? token ?? tr("no explanation", "sem explicação"))"
}

private func check(_ title: String, _ run: () async throws -> String) async -> Check {
    do { return Check(title: title, ok: true, detail: try await run()) }
    catch { return Check(title: title, ok: false, detail: error.localizedDescription) }
}

// MARK: - Apple

enum AppleStore {
    static func token(_ c: AppleCredentials, now: Date = Date()) throws -> String {
        let key: P256.Signing.PrivateKey
        do { key = try P256.Signing.PrivateKey(pemRepresentation: c.privateKey) }
        catch { throw StoreError(tr("The .p8 file doesn't look like an Apple key.", "O arquivo .p8 não parece ser uma chave da Apple.")) }
        let time = Int(now.timeIntervalSince1970)
        let message = try unsignedJWT(
            header: ["alg": "ES256", "kid": c.keyID, "typ": "JWT"],
            claims: ["iss": c.issuerID, "iat": time, "exp": time + 600, "aud": "appstoreconnect-v1"])
        let signature = try key.signature(for: Data(message.utf8))
        return message + "." + base64URL(signature.rawRepresentation)
    }

    static func get(_ path: String, _ token: String) async throws -> (status: Int, data: Data) {
        var request = URLRequest(url: URL(string: "https://api.appstoreconnect.apple.com" + path)!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await send(request)
    }

    static func list(_ path: String, _ token: String) async throws -> [[String: Any]] {
        let response = try await get(path, token)
        guard response.status == 200 else { throw StoreError(reason(response.status, response.data)) }
        return object(response.data)["data"] as? [[String: Any]] ?? []
    }

    static func test(_ c: AppleCredentials) async -> [Check] {
        var token = ""
        var apps: [(id: String, name: String)] = []
        let first = await check(tr("Sign in and list apps", "Entrar e listar os apps")) {
            token = try Self.token(c)
            apps = try await list("/v1/apps?limit=200", token).compactMap { item in
                guard let id = item["id"] as? String,
                      let name = (item["attributes"] as? [String: Any])?["name"] as? String else { return nil }
                return (id, name)
            }
            return "\(apps.count) apps: " + apps.map(\.name).joined(separator: ", ")
        }
        guard first.ok else { return [first] }
        var checks = [first]

        checks.append(await check(tr("Version status", "Status das versões")) {
            var lines: [String] = []
            for app in apps.prefix(20) {
                let version = try await list("/v1/apps/\(app.id)/appStoreVersions?limit=1", token).first?["attributes"] as? [String: Any]
                let state = version?["appVersionState"] as? String ?? version?["appStoreState"] as? String
                lines.append("\(app.name) \(version?["versionString"] as? String ?? "—"): \(state ?? tr("no version", "sem versão"))")
            }
            return lines.joined(separator: "\n")
        })

        checks.append(await check(tr("Reviews", "Avaliações")) {
            var total = 0
            for app in apps.prefix(20) {
                total += try await list("/v1/apps/\(app.id)/customerReviews?limit=5&sort=-createdDate", token).count
            }
            return tr("Access OK. \(total) recent reviews found.", "Leitura liberada. \(total) avaliações recentes encontradas.")
        })

        checks.append(await check(tr("Downloads and sales", "Downloads e vendas")) {
            guard !Vendor.number(c).isEmpty else { throw StoreError(tr("The vendor number is missing.", "Falta o número de fornecedor.")) }
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX")
            day.dateFormat = "yyyy-MM-dd"
            let date = day.string(from: Date().addingTimeInterval(-2 * 86_400))
            let vendor = Vendor.number(c)
            let response = try await get("/v1/salesReports?filter%5Bfrequency%5D=DAILY&filter%5BreportType%5D=SALES"
                + "&filter%5BreportSubType%5D=SUMMARY&filter%5BvendorNumber%5D=\(vendor)&filter%5BreportDate%5D=\(date)", token)
            switch response.status {
            case 200: return tr("Report for \(date) received.", "Relatório de \(date) recebido.")
            case 404: return tr("Access OK, no report for \(date).", "Acesso liberado, sem relatório para \(date).")
            default: throw StoreError(reason(response.status, response.data))
            }
        })
        return checks
    }
}

// MARK: - Google

enum GooglePlay {
    /// O Google entrega a chave em PKCS#8; o sistema quer só a parte RSA de dentro.
    static func rsaKey(_ pem: String) throws -> SecKey {
        let invalid = StoreError(tr("The key inside the .json couldn't be read.", "A chave dentro do .json não pôde ser lida."))
        let body = pem.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }.joined()
        guard let der = Data(base64Encoded: body) else { throw invalid }
        let bytes = [UInt8](der)
        var i = 0

        func enter(_ tag: UInt8) throws -> Int {
            guard i + 2 <= bytes.count, bytes[i] == tag else { throw invalid }
            var length = Int(bytes[i + 1])
            i += 2
            if length > 0x7f {
                let count = length & 0x7f
                guard count <= 4, i + count <= bytes.count else { throw invalid }
                length = bytes[i ..< i + count].reduce(0) { $0 << 8 | Int($1) }
                i += count
            }
            guard i + length <= bytes.count else { throw invalid }
            return length
        }

        _ = try enter(0x30)        // envelope
        i += try enter(0x02)       // versão
        i += try enter(0x30)       // algoritmo
        let length = try enter(0x04) // a chave RSA
        let attributes = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                          kSecAttrKeyClass as String: kSecAttrKeyClassPrivate] as CFDictionary
        guard let key = SecKeyCreateWithData(Data(bytes[i ..< i + length]) as CFData, attributes, nil) else { throw invalid }
        return key
    }

    // Endereço fixo de propósito: nunca usar o que vier escrito no arquivo.
    private static let tokenURL = "https://oauth2.googleapis.com/token"

    static func assertion(_ c: GoogleCredentials, now: Date = Date()) throws -> String {
        let time = Int(now.timeIntervalSince1970)
        let scopes = ["androidpublisher", "playdeveloperreporting", "devstorage.read_only"]
            .map { "https://www.googleapis.com/auth/" + $0 }.joined(separator: " ")
        let message = try unsignedJWT(
            header: ["alg": "RS256", "typ": "JWT"],
            claims: ["iss": c.clientEmail, "scope": scopes, "aud": tokenURL, "iat": time, "exp": time + 3600])
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(try rsaKey(c.privateKey), .rsaSignatureMessagePKCS1v15SHA256,
                                                    Data(message.utf8) as CFData, &error) as Data?
        else { throw StoreError(tr("Couldn't sign with the Google key.", "Não foi possível assinar com a chave do Google.")) }
        return message + "." + base64URL(signature)
    }

    private static func accessToken(_ c: GoogleCredentials) async throws -> String {
        var request = URLRequest(url: URL(string: tokenURL)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=\(try assertion(c))".utf8)
        let response = try await send(request)
        guard response.status == 200, let token = object(response.data)["access_token"] as? String
        else { throw StoreError(reason(response.status, response.data)) }
        return token
    }

    private static func get(_ url: String, _ token: String) async throws -> [String: Any] {
        guard let url = URL(string: url) else { throw StoreError(tr("Invalid address.", "Endereço inválido.")) }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let response = try await send(request)
        // 204 = lista vazia
        guard response.status == 200 || response.status == 204 else { throw StoreError(reason(response.status, response.data)) }
        return object(response.data)
    }

    private static let publisher = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/"

    static func test(_ c: GoogleCredentials) async -> [Check] {
        var token = ""
        let login = await check(tr("Sign in with the service account", "Entrar com a conta de serviço")) {
            token = try await accessToken(c)
            return c.clientEmail
        }
        guard login.ok else { return [login] }
        var checks = [login]

        var apps: [(package: String, name: String)] = []
        checks.append(await check(tr("List apps", "Listar os apps")) {
            let found = try await get("https://playdeveloperreporting.googleapis.com/v1beta1/apps:search?pageSize=100", token)
            apps = (found["apps"] as? [[String: Any]] ?? []).compactMap { item in
                guard let package = item["packageName"] as? String else { return nil }
                return (package, item["displayName"] as? String ?? package)
            }
            guard !apps.isEmpty else { throw StoreError(tr("The account signed in but sees no app. Check the invitation in Play Console.", "A conta entrou, mas não enxerga nenhum app. Confira o convite no Play Console.")) }
            return "\(apps.count) apps: " + apps.map(\.name).joined(separator: ", ")
        })

        if !apps.isEmpty {
            checks.append(await check(tr("Version status", "Status das versões")) {
                var lines: [String] = []
                for app in apps.prefix(20) {
                    let found = try await get("\(publisher)\(app.package)/tracks/production/releases", token)
                    let releases = (found["releases"] as? [[String: Any]] ?? []).map {
                        let state = ($0["releaseLifecycleState"] as? String ?? "?")
                            .replacingOccurrences(of: "RELEASE_LIFECYCLE_STATE_", with: "")
                        return "\($0["releaseName"] as? String ?? "—") \(state)"
                    }
                    lines.append("\(app.name): " + (releases.isEmpty ? tr("nothing in production", "nada em produção") : releases.joined(separator: ", ")))
                }
                return lines.joined(separator: "\n")
            })

            checks.append(await check(tr("Reviews", "Avaliações")) {
                var total = 0
                for app in apps.prefix(20) {
                    total += (try await get("\(publisher)\(app.package)/reviews?maxResults=10", token)["reviews"] as? [Any])?.count ?? 0
                }
                return tr("Access OK. \(total) recent reviews found.", "Leitura liberada. \(total) avaliações recentes encontradas.")
            })
        }

        checks.append(await check(tr("Downloads and sales", "Downloads e vendas")) {
            let bucket = c.bucket.replacingOccurrences(of: "gs://", with: "")
                .split(separator: "/").first.map(String.init) ?? ""
            guard bucket.hasPrefix("pubsite_"), bucket.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
            else { throw StoreError(tr("The reports folder address is missing (it starts with pubsite_).", "Falta o endereço da pasta de relatórios (começa com pubsite_).")) }
            var found: [String] = []
            for folder in ["stats/installs/", "sales/"] {
                let list = try await get("https://storage.googleapis.com/storage/v1/b/\(bucket)/o?prefix=\(folder)&maxResults=1000", token)
                found.append("\((list["items"] as? [Any])?.count ?? 0) " + tr("files in", "arquivos em") + " \(folder)")
            }
            return found.joined(separator: ", ")
        })
        return checks
    }
}
