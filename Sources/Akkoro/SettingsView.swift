import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage(MenuIcon.key) private var menuIcon = MenuIcon.fallback
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var tab = Vault.exists("apple") ? 0 : 1
    @AppStorage(Rates.currencyKey) private var currency = "USD"

    var body: some View {
        TabView(selection: $tab) {
            general.tabItem { Label(tr("General", "Geral"), systemImage: "gearshape") }.tag(0)
            AccountsView().tabItem { Label(tr("Accounts", "Contas"), systemImage: "person.crop.circle") }.tag(1)
            MessagesView().tabItem { Label(tr("Messages", "Mensagens"), systemImage: "text.bubble") }.tag(2)
        }
        .frame(width: 480, height: 480)
    }

    private var general: some View {
        Form {
            Section(tr("Menu bar icon", "Ícone na barra de menu")) {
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
                        .accessibilityLabel(tr("Icon \(number)", "Ícone \(number)"))
                        .accessibilityAddTraits(menuIcon == number ? .isSelected : [])
                    }
                }
            }
            Section(tr("General", "Geral")) {
                Picker(tr("Sales currency", "Moeda das vendas"), selection: $currency) {
                    Text(tr("US dollar (US$)", "Dólar (US$)")).tag("USD")
                    Text(tr("Brazilian real (R$)", "Real (R$)")).tag("BRL")
                    Text("Euro (€)").tag("EUR")
                }
                Toggle(tr("Open at login", "Abrir junto com o Mac"), isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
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
            loginError = tr("Couldn't change it. Move the app to the Applications folder and try again.", "Não foi possível alterar. Mova o app para a pasta Aplicativos e tente de novo.")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
