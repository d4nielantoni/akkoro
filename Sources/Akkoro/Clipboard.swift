import AppKit
import Combine
import SwiftUI

/// Preenche os códigos quando a pessoa copia na página da Apple.
/// Só olha a área de transferência enquanto um desses campos está esperando.
enum Clipboard {
    static var text: String {
        (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func issuerID(_ text: String) -> String? { UUID(uuidString: text) == nil ? nil : text }

    /// Aceita só o número ou a linha inteira ("Fornecedor nº 12345678").
    static func vendorNumber(_ text: String) -> String? {
        guard text.count < 60 else { return nil }
        let runs = text.split(whereSeparator: { !$0.isNumber }).filter { (8...9).contains($0.count) }
        return runs.count == 1 ? String(runs[0]) : nil
    }
}

/// O número de fornecedor só é aceito se foi copiado depois de a pessoa abrir a página.
enum VendorCapture {
    private static let key = "vendorSince"

    static func startWaiting() {
        UserDefaults.standard.set(NSPasteboard.general.changeCount, forKey: key)
    }

    static func openPage() {
        startWaiting()
        NSWorkspace.shared.open(ApplePage.payments)
    }

    @MainActor static func take() {
        guard let since = UserDefaults.standard.object(forKey: key) as? Int,
              NSPasteboard.general.changeCount != since,
              let number = Clipboard.vendorNumber(Clipboard.text) else { return }
        UserDefaults.standard.set(number, forKey: Vendor.key)
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Cartão da aba de números enquanto falta o número de fornecedor.
struct VendorCard: View {
    @State private var typed = ""
    private let timer = Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("See your sales", "Ver suas vendas")).fontWeight(.semibold)
            Text(tr("Copy your vendor number on Apple's page. It fills in by itself.",
                    "Copie seu número de fornecedor na página da Apple. Ele entra sozinho."))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            // Desenho de onde o número fica na página.
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Payments and Financial Reports", "Pagamentos e relatórios financeiros"))
                    .font(.system(size: 9, weight: .semibold))
                Divider()
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 90, height: 5)
                Text(tr("Vendor # 00000000", "Fornecedor nº 00000000"))
                    .font(.system(size: 9))
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 1.5))
                Capsule().fill(.secondary.opacity(0.2)).frame(width: 150, height: 5)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(.secondary.opacity(0.1)))
            .accessibilityHidden(true)
            Button(tr("Open Apple's page", "Abrir página da Apple"), action: VendorCapture.openPage)
                .buttonStyle(.borderedProminent)
            TextField(tr("Or type it here", "Ou digite aqui"), text: $typed)
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .onSubmit(save)
            if !typed.isEmpty {
                Button(tr("Save", "Salvar"), action: save).disabled(Clipboard.vendorNumber(typed) == nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: VendorCapture.startWaiting)
        .onReceive(timer) { _ in VendorCapture.take() }
    }

    private func save() {
        guard let number = Clipboard.vendorNumber(typed) else { return }
        UserDefaults.standard.set(number, forKey: Vendor.key)
    }
}
