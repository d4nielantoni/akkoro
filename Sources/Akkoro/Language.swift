import Foundation

/// O app segue o idioma principal do Mac: português se for português, inglês nos demais.
let speaksPortuguese = Locale.preferredLanguages.first?.hasPrefix("pt") ?? false

/// Para datas, horas e valores.
let appLocale = Locale(identifier: speaksPortuguese ? "pt_BR" : "en_US")

func tr(_ english: String, _ portuguese: String) -> String {
    speaksPortuguese ? portuguese : english
}
