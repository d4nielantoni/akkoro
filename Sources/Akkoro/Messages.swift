import Foundation

/// Textos prontos para "O que há de novo", um por idioma.
struct Message: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var texts: [String: String] // "en", "pt", "es"

    static let languages = ["en", "pt", "es"]

    static var builtIn: [Message] {
        [Message(id: "fixes", name: tr("Bug fixes", "Correções"), texts: [
            "en": "Bug fixes and stability improvements.",
            "pt": "Correções de erros e melhorias de estabilidade.",
            "es": "Corrección de errores y mejoras de estabilidad."]),
         Message(id: "improvements", name: tr("Improvements", "Melhorias"), texts: [
            "en": "Small improvements to make the app easier and faster to use.",
            "pt": "Pequenas melhorias para deixar o app mais fácil e rápido de usar.",
            "es": "Pequeñas mejoras para que la app sea más fácil y rápida de usar."])]
    }

    /// Lê uma tabela como "| Português (Brasil) | texto |", o formato de um arquivo de notas.
    static func texts(fromNotes markdown: String) -> [String: String] {
        var found: [String: String] = [:]
        for line in markdown.split(whereSeparator: \.isNewline) {
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard line.hasPrefix("|"), cells.count >= 2, !cells[1].isEmpty else { continue }
            let label = cells[0].folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            for (language, names) in [("pt", ["portugu"]), ("en", ["ingl", "english"]), ("es", ["espa", "spanish"])]
            where names.contains(where: label.hasPrefix) {
                found[language] = cells[1]
            }
        }
        return found
    }
}

/// Guardados nas preferências: não são segredo.
enum MessageStore {
    private static let key = "messages"
    private static let defaultKey = "defaultMessage"

    static var all: [Message] {
        get {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Message].self, from: $0) } ?? Message.builtIn
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// A padrão do app; sem ela, a padrão geral; sem ela, a primeira.
    static func preferred(for appID: String?) -> Message? {
        let defaults = UserDefaults.standard
        let id = appID.flatMap { defaults.string(forKey: "\(defaultKey).\($0)") } ?? defaults.string(forKey: defaultKey)
        return all.first { $0.id == id } ?? all.first
    }

    static func setPreferred(_ id: String, for appID: String? = nil) {
        UserDefaults.standard.set(id, forKey: appID.map { "\(defaultKey).\($0)" } ?? defaultKey)
    }
}
