import AppKit
import ServiceManagement
import SwiftUI

private enum Pane: String, CaseIterable, Identifiable {
    case general, store, messages, robot, about
    var id: Self { self }
    var title: String {
        switch self {
        case .general: tr("General", "Geral")
        case .store: "App Store"
        case .messages: tr("Messages", "Mensagens")
        case .robot: tr("Robot", "Robô")
        case .about: tr("About", "Sobre")
        }
    }
}

/// Janela de ajustes: menu lateral à esquerda e a página escolhida à direita.
struct SettingsView: View {
    @AppStorage(MenuIcon.key) private var menuIcon = MenuIcon.fallback
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var pane: Pane = Vault.exists("apple") ? .general : .store
    @AppStorage(Rates.currencyKey) private var currency = "USD"

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(pane.title).font(.title2.weight(.semibold)).padding(.horizontal, 20).padding(.top, 20)
                detail
            }
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(minWidth: 720, minHeight: 500)
        .ignoresSafeArea() // a janela não tem barra de título própria
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Pane.allCases.filter { $0 != .robot || Robot().installed }) { item in
                Button { pane = item } label: {
                    HStack(spacing: 8) {
                        icon(item).frame(width: 20)
                        Text(item.title)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .contentShape(Rectangle())
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(pane == item ? Color.accentColor.opacity(0.25) : .clear))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(pane == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 48) // espaço dos botões de fechar e minimizar
        .frame(width: 200)
        .background(Color.primary.opacity(0.04))
    }

    @ViewBuilder private func icon(_ item: Pane) -> some View {
        switch item {
        case .general: Image(systemName: "gearshape")
        case .store: Image(systemName: "person.crop.circle")
        case .messages: Image(systemName: "text.bubble")
        case .robot: Image(nsImage: RobotIcon.image).renderingMode(.template)
        case .about: Image(systemName: "info.circle")
        }
    }

    @ViewBuilder private var detail: some View {
        switch pane {
        case .general: general
        case .store: AccountsView()
        case .messages: MessagesView()
        case .robot: ScrollView { RobotView().padding(20) }
        case .about: AboutView()
        }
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

private struct AboutView: View {
    @ObservedObject private var data = StoreData.shared
    @State private var checked = false
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            Text("Akkoro").font(.title.weight(.semibold))
            Text(tr("Version \(version)", "Versão \(version)")).foregroundStyle(.secondary)
            if let release = data.release {
                Link(tr("Get version \(release.version)", "Baixar a versão \(release.version)"), destination: release.page)
                    .buttonStyle(.borderedProminent)
            } else {
                Button(tr("Check for updates", "Procurar atualizações")) {
                    data.checkForUpdate()
                    checked = true
                }
                if checked { Text(tr("No newer version found.", "Nenhuma versão mais nova encontrada.")).font(.caption).foregroundStyle(.secondary) }
            }
            Link("GitHub", destination: URL(string: "https://github.com/d4nielantoni/akkoro")!)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }
}
