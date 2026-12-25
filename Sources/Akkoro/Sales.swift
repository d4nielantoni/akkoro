import Foundation

// Downloads e vendas vêm dos relatórios diários da Apple (texto separado por tab, compactado).

/// Um dia de relatório, já somado por app.
struct SalesDay {
    let date: String // yyyy-MM-dd
    var downloads: [String: Int] = [:]                 // por app
    var money: [String: [String: Decimal]] = [:]       // por app e por moeda

    /// `appBySKU` liga as compras dentro do app ao app que as vendeu.
    init(date: String, report: String = "", appBySKU: [String: String] = [:]) {
        self.date = date
        var rows = report.split(whereSeparator: \.isNewline).map {
            $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        }
        guard !rows.isEmpty else { return }
        let header = rows.removeFirst()
        for row in rows {
            func value(_ name: String) -> String {
                header.firstIndex(of: name).flatMap { $0 < row.count ? row[$0] : nil }?
                    .trimmingCharacters(in: .whitespaces) ?? ""
            }
            let app = appBySKU[value("Parent Identifier")] ?? value("Apple Identifier")
            let units = Int(value("Units")) ?? 0
            let type = value("Product Type Identifier")
            // 1, 1F, 1T e F1 são downloads novos; 3 é baixar de novo e 7 é atualização.
            if type.hasPrefix("1") || type == "F1" { downloads[app, default: 0] += units }
            let each = Decimal(string: value("Developer Proceeds"), locale: Locale(identifier: "en_US_POSIX")) ?? 0
            if each != 0 { money[app, default: [:]][value("Currency of Proceeds"), default: 0] += each * Decimal(units) }
        }
    }
}

extension Array where Element == SalesDay {
    /// `app` nulo soma todos.
    func downloads(_ app: String? = nil) -> Int {
        reduce(0) { total, day in total + day.downloads.filter { app == nil || $0.key == app }.values.reduce(0, +) }
    }

    /// Soma tudo na moeda escolhida. Sem cotação para alguma moeda, ela aparece à parte.
    func money(_ app: String? = nil, in currency: String, rates: [String: Double]) -> String {
        var total: [String: Double] = [currency: 0]
        for day in self {
            for (id, values) in day.money where app == nil || id == app {
                for (code, value) in values {
                    let amount = NSDecimalNumber(decimal: value).doubleValue
                    if code != currency, let from = rates[code], let to = rates[currency], from > 0 {
                        total[currency, default: 0] += amount / from * to
                    } else {
                        total[code, default: 0] += amount
                    }
                }
            }
        }
        return total.sorted { ($0.key == currency ? "" : $0.key) < ($1.key == currency ? "" : $1.key) }
            .map { $0.value.formatted(.currency(code: $0.key).locale(appLocale)) }
            .joined(separator: " + ")
    }
}

/// Relatórios já baixados não mudam, então ficam na memória.
actor SalesReports {
    static let shared = SalesReports()
    private var cache: [String: SalesDay] = [:] // por fornecedor e dia

    static func gunzip(_ data: Data) throws -> String {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b else { throw StoreError(tr("Unexpected report format.", "Relatório em formato inesperado.")) }
        let flags = bytes[3]
        var start = 10
        if flags & 0x04 != 0 { start += 2 + Int(bytes[start]) + Int(bytes[start + 1]) << 8 }
        for flag in [UInt8(0x08), 0x10] where flags & flag != 0 {
            while start < bytes.count, bytes[start] != 0 { start += 1 }
            start += 1
        }
        if flags & 0x02 != 0 { start += 2 }
        guard start < bytes.count - 8 else { throw StoreError(tr("Unexpected report format.", "Relatório em formato inesperado.")) }
        let body = Data(bytes[start ..< bytes.count - 8]) as NSData
        return String(decoding: try body.decompressed(using: .zlib) as Data, as: UTF8.self)
    }

    /// Os últimos 30 dias que a Apple já publicou, do mais antigo ao mais novo.
    func last30(vendorNumber: String, appBySKU: [String: String], token: String) async throws -> [SalesDay] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "America/Los_Angeles") // o dia da Apple
        format.dateFormat = "yyyy-MM-dd"

        var days: [SalesDay] = []
        var back = 1
        while days.count < 30, back <= 33 {
            let date = format.string(from: Date().addingTimeInterval(Double(-back) * 86_400))
            back += 1
            if let known = cache["\(vendorNumber)|\(date)"] { days.append(known); continue }
            let response = try await AppleStore.get("/v1/salesReports?filter%5Bfrequency%5D=DAILY&filter%5BreportType%5D=SALES"
                + "&filter%5BreportSubType%5D=SUMMARY&filter%5BvendorNumber%5D=\(vendorNumber)&filter%5BreportDate%5D=\(date)", token)
            switch response.status {
            case 200:
                let day = SalesDay(date: date, report: try Self.gunzip(response.data), appBySKU: appBySKU)
                cache["\(vendorNumber)|\(date)"] = day
                days.append(day)
            case 404:
                // Antes do primeiro dia publicado não é "zero vendas": ainda não saiu.
                if days.isEmpty, back <= 4 { continue }
                days.append(SalesDay(date: date))
            default:
                throw StoreError(tr("Sales: error \(response.status). Check the vendor number and the key's role.",
                                     "Vendas: erro \(response.status). Confira o número de fornecedor e o perfil da chave."))
            }
        }
        return days.reversed()
    }
}
