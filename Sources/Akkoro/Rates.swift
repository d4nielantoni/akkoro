import Foundation

/// Cotações do dia para somar vendas de moedas diferentes.
/// Fonte: open.er-api.com (ExchangeRate-API). O pedido não leva nenhum dado da pessoa.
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
        guard let (data, _) = try? await URLSession.shared.data(from: URL(string: "https://open.er-api.com/v6/latest/USD")!),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rates = body["rates"] as? [String: NSNumber], !rates.isEmpty
        else { return cached }
        let table = rates.mapValues(\.doubleValue)
        UserDefaults.standard.set(table, forKey: tableKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: dateKey)
        return table
    }
}
