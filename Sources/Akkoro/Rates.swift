import Foundation

/// Cotações do dia para somar vendas de moedas diferentes.
/// Fonte aberta (CC0): github.com/fawazahmed0/exchange-api. O pedido não leva nenhum dado da pessoa.
enum Rates {
    static let currencyKey = "displayCurrency" // o padrão é dólar
    private static let tableKey = "rates"      // quanto vale 1 dólar em cada moeda
    private static let dateKey = "ratesDate"

    static var cached: [String: Double] {
        UserDefaults.standard.dictionary(forKey: tableKey) as? [String: Double] ?? [:]
    }

    /// Busca de novo no máximo duas vezes por dia; sem internet, fica com a última.
    static func load() async -> [String: Double] {
        let age = Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: dateKey)
        if age < 12 * 3600, !cached.isEmpty { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: URL(string: "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json")!),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rates = body["usd"] as? [String: NSNumber], !rates.isEmpty
        else { return cached }
        // A fonte usa códigos em minúsculas; a Apple, em maiúsculas.
        let table = Dictionary(rates.map { ($0.key.uppercased(), $0.value.doubleValue) }, uniquingKeysWith: { a, _ in a })
        UserDefaults.standard.set(table, forKey: tableKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: dateKey)
        return table
    }
}
