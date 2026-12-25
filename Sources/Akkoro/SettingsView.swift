import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage(MenuIcon.key) private var menuIcon = MenuIcon.fallback
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage(Rates.currencyKey) private var currency = "USD"

    var body: some View {
        TabView {
            general.tabItem { Label("Geral", systemImage: "gearshape") }
            AccountsView().tabItem { Label("Contas", systemImage: "person.crop.circle") }
        }
        .frame(width: 480, height: 480)
    }

    private var general: some View {
        Form {
            Section("Ícone na barra de menu") {
                HStack(spacing: 8) {
                    ForEach(MenuIcon.all, id: \.self) { number in
                        Button { menuIcon = number } label: {
                            Image(nsImage: MenuIcon.image(number, size: 28))
                                .renderingMode(.template)
                                .frame(width: 48, height: 44)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.06)))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(menuIcon == number ? Color.accentColor : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ícone \(number)")
                        .accessibilityAddTraits(menuIcon == number ? .isSelected : [])
                    }
                }
            }
            Section("Geral") {
                Picker("Moeda das vendas", selection: $currency) {
                    Text("Dólar (US$)").tag("USD")
                    Text("Real (R$)").tag("BRL")
                    Text("Euro (€)").tag("EUR")
                }
                Toggle("Abrir junto com o Mac", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Não foi possível alterar. Mova o app para a pasta Aplicativos e tente de novo."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
