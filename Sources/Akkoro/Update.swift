import Foundation

/// Versão nova do Akkoro, publicada nas releases do repositório.
struct AppRelease: Equatable {
    let version: String
    let page: URL

    private static let repository = "d4nielantoni/akkoro"

    /// Nulo quando não há release, sem internet ou quando esta já é a mais nova.
    static func newer() async -> AppRelease? {
        guard let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return read(data, current: current)
    }

    static func read(_ data: Data, current: String) -> AppRelease? {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = body["tag_name"] as? String,
              let address = body["html_url"] as? String,
              address.hasPrefix("https://github.com/\(repository)/"), // só abre páginas do próprio projeto
              let page = URL(string: address)
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.compare(current, options: .numeric) == .orderedDescending else { return nil }
        return AppRelease(version: version, page: page)
    }
}
