import Charts
import SwiftUI

private enum Metrics {
    static let width: CGFloat = 332
    static let inset: CGFloat = 12
    static let maxBodyHeight: CGFloat = 440
}

private enum Tab: String, CaseIterable, Identifiable {
    case today, apps, numbers, reviews, robot
    var id: Self { self }
    var title: String {
        switch self {
        case .today: tr("Today", "Hoje")
        case .apps: "Apps"
        case .numbers: tr("Numbers", "Números")
        case .reviews: tr("Reviews", "Avaliações")
        case .robot: tr("Robot", "Robô")
        }
    }
    var symbol: String {
        switch self {
        case .today: "bell"
        case .apps: "square.grid.2x2"
        case .numbers: "chart.bar"
        case .reviews: "star"
        case .robot: "" // desenhado em RobotIcon: o sistema não tem um símbolo de robô
        }
    }
}

private func line(_ scheme: ColorScheme) -> Color {
    (scheme == .light ? Color.black : .white).opacity(0.1)
}

/// Cartão usado em todo o painel.
private struct Card: ViewModifier {
    var radius: CGFloat = 10
    var padding: CGFloat = 10
    var highlighted = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .background(shape.fill(Color.white.opacity(scheme == .light ? (highlighted ? 0.7 : 0.38)
                                                                        : (highlighted ? 0.13 : 0.075))))
            .overlay(shape.strokeBorder(line(scheme), lineWidth: 0.7))
    }
}

private extension View {
    func card(radius: CGFloat = 10, padding: CGFloat = 10, highlighted: Bool = false) -> some View {
        modifier(Card(radius: radius, padding: padding, highlighted: highlighted))
    }
}

/// Botão em forma de cartão: acende ao passar o mouse e afunda ao clicar.
private struct CardButton: ButtonStyle {
    var radius: CGFloat = 10
    var padding: CGFloat = 10
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .card(radius: radius, padding: padding, highlighted: hovering)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

/// Altura do conteúdo, para o painel ter só o tamanho que precisa.
private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PanelView: View {
    let openSettings: () -> Void
    var openSubmit: (StoreApp) -> Void = { _ in }

    @ObservedObject private var data = StoreData.shared
    @State private var tab = Tab.today
    @State private var selected: StoreApp.ID?
    @State private var period = 7
    @State private var hoveredDay: String? // barra sob o mouse
    @AppStorage(Rates.currencyKey) private var currency = "USD"
    @State private var contentHeight: CGFloat = 360
    @AppStorage(MenuIcon.key) private var menuIcon = MenuIcon.fallback
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: MenuIcon.image(menuIcon, size: 34))
                .renderingMode(.template)
                .foregroundStyle(.primary)
                .padding(.top, 2)
                .accessibilityLabel("Akkoro")
            tabBar
            ScrollView {
                VStack(alignment: .leading, spacing: 6) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(contentHeight, Metrics.maxBodyHeight))
            .onPreferenceChange(HeightKey.self) { contentHeight = $0 }
            footer
        }
        .padding(Metrics.inset)
        .frame(width: Metrics.width)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases.filter { $0 != .robot || Robot().installed }) { item in
                let active = tab == item
                Button {
                    tab = item
                    selected = nil
                } label: {
                    Group {
                        if item == .robot { Image(nsImage: RobotIcon.image).renderingMode(.template) }
                        else { Image(systemName: item.symbol) }
                    }
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(active ? Color.accentColor : .secondary)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? Color.accentColor.opacity(0.2) : .clear))
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .card(radius: 12, padding: 4)
    }

    @ViewBuilder private var content: some View {
        if let release = data.release {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Akkoro \(release.version) is available", "Akkoro \(release.version) disponível")).fontWeight(.semibold)
                Link(tr("Get the update", "Baixar a atualização"), destination: release.page)
                    .font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        if tab == .robot {
            RobotView()
        } else if !data.connected {
            notice(tr("Connect the App Store", "Conecte a App Store"), tr("It takes three steps.", "São três passos."))
            Button(action: openSettings) {
                Text(tr("Open Settings", "Abrir Ajustes")).font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(CardButton(radius: 7, padding: 0))
        } else {
            if let error = data.error { notice(tr("Couldn't refresh", "Não consegui atualizar"), error) }
            if data.apps.isEmpty {
                if data.loading { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
                else if data.error == nil { notice(tr("No apps", "Nenhum app"), tr("This account has no apps yet.", "Esta conta ainda não tem apps.")) }
            } else {
                page
                updated
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .today:
            let pending = data.apps.filter(\.needsYou)
            title(tr("Needs you", "Precisa de você"), count: pending.count)
            if pending.isEmpty { notice(tr("All clear", "Nada pendente"), tr("No app needs you right now.", "Nenhum app precisa de você agora.")) }
            ForEach(pending) { row($0) }
            if data.apps.count > pending.count {
                title(tr("On track", "Andando sozinho"))
                group(data.apps.filter { !$0.needsYou })
            }
            if let last = data.sales.last {
                title(dayTitle(last.date))
                totals([last])
            }
        case .apps:
            if let app = data.apps.first(where: { $0.id == selected }) {
                detail(app)
            } else {
                title(tr("Your apps", "Seus apps"), count: data.apps.count)
                group(data.apps)
            }
        case .numbers:
            numbers
        case .robot:
            EmptyView() // tratado acima: não depende da conta conectada
        case .reviews:
            title(tr("Recent reviews", "Avaliações recentes"))
            if data.reviews.isEmpty { notice(tr("No reviews", "Sem avaliações"), tr("No written reviews yet.", "Nenhuma avaliação com texto por enquanto.")) }
            ForEach(data.reviews.prefix(20)) { review($0) }
        }
    }

    @ViewBuilder private var numbers: some View {
        if let error = data.salesError { notice(tr("Couldn't read sales", "Não consegui ler as vendas"), error) }
        if data.needsVendor {
            VendorCard().card()
        } else if data.sales.isEmpty {
            if data.loading {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(tr("Loading sales…", "Carregando as vendas…")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            }
        } else {
            let days = Array(data.sales.suffix(period))
            Picker(tr("Period", "Período"), selection: $period) {
                Text(tr("1 day", "1 dia")).tag(1)
                Text(tr("7 days", "7 dias")).tag(7)
                Text(tr("30 days", "30 dias")).tag(30)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            totals(days)
            title(tr("Downloads per day", "Downloads por dia"))
            Chart(data.sales.suffix(7), id: \.date) { day in
                BarMark(x: .value(tr("Day", "Dia"), String(day.date.suffix(2))), y: .value("Downloads", [day].downloads()))
                    .foregroundStyle(Color.accentColor.gradient)
                    .cornerRadius(3)
                    .opacity(hoveredDay == nil || hoveredDay == String(day.date.suffix(2)) ? 1 : 0.4)
                    .annotation(position: .top, spacing: 2) {
                        if hoveredDay == String(day.date.suffix(2)) {
                            Text("\([day].downloads())").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        }
                    }
            }
            .chartYAxis(.hidden)
            // Folga no topo para o número caber sobre a barra mais alta.
            .chartYScale(domain: 0 ... Double(max(data.sales.suffix(7).map { [$0].downloads() }.max() ?? 0, 1)) * 1.25)
            .chartOverlay { chart in
                GeometryReader { area in
                    Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                        if case .active(let point) = phase, let frame = chart.plotFrame {
                            hoveredDay = chart.value(atX: point.x - area[frame].origin.x, as: String.self)
                        } else {
                            hoveredDay = nil
                        }
                    }
                }
            }
            .frame(height: 80)
            .card()
            title(tr("By app", "Por app"))
            VStack(spacing: 8) {
                ForEach(data.apps) { app in
                    HStack(alignment: .firstTextBaseline) {
                        Text(app.name)
                        Spacer()
                        Text("\(days.downloads(app.id)) downloads").foregroundStyle(.secondary)
                        Text(days.money(app.id, in: currency, rates: data.rates)).fontWeight(.semibold).multilineTextAlignment(.trailing)
                            .frame(minWidth: 64, alignment: .trailing)
                    }
                    .font(.system(size: 12))
                }
            }
            .card()
            Text(tr("Through \(shortDate(data.sales.last?.date ?? "")). Your proceeds, converted at today's rate; Apple's payment may differ.",
                    "Até \(shortDate(data.sales.last?.date ?? "")). Valor que você recebe, convertido pela cotação de hoje; o pagamento da Apple pode variar."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func shortDate(_ date: String) -> String {
        let parts = date.split(separator: "-")
        guard parts.count == 3 else { return date }
        return tr("\(parts[1])/\(parts[2])", "\(parts[2])/\(parts[1])")
    }

    private func dayTitle(_ date: String) -> String { tr("Day", "Dia") + " " + shortDate(date) }

    private func totals(_ days: [SalesDay]) -> some View {
        HStack {
            number("Downloads", "\(days.downloads())")
            Divider().frame(height: 30)
            number(tr("Sales", "Vendas"), days.money(in: currency, rates: data.rates))
        }
        .card()
    }

    private func number(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(2).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var updated: some View {
        HStack {
            if let date = data.updatedAt { Text(tr("Updated at", "Atualizado às") + " " + date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(appLocale))) }
            Spacer()
            Button(data.loading ? tr("Refreshing…", "Atualizando…") : tr("Refresh", "Atualizar")) { data.refresh() }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .disabled(data.loading)
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .padding(.top, 6)
    }

    private func notice(_ heading: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(heading).fontWeight(.semibold)
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func review(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(review.app).fontWeight(.semibold)
                Spacer()
                HStack(spacing: 1) {
                    ForEach(1...5, id: \.self) { star in
                        Image(systemName: star <= review.score ? "star.fill" : "star")
                            .font(.system(size: 9))
                            .foregroundStyle(star <= review.score ? Color.yellow : .secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("\(review.score) of 5", "\(review.score) de 5"))
            }
            if !review.title.isEmpty { Text(review.title).font(.system(size: 12, weight: .medium)) }
            Text(review.text).font(.system(size: 12)).foregroundStyle(.secondary)
            if let date = review.date {
                Text(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(appLocale))).font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func open(_ app: StoreApp) {
        tab = .apps
        selected = app.id
    }

    /// App que pede ação: cartão próprio, com o que fazer.
    private func row(_ app: StoreApp) -> some View {
        Button { open(app) } label: { rowContent(app) }
            .buttonStyle(CardButton())
    }

    /// Apps tranquilos ficam juntos num cartão só, para pesar menos.
    private func group(_ apps: [StoreApp]) -> some View {
        VStack(spacing: 0) {
            ForEach(apps) { app in
                if app.id != apps.first?.id { Divider().padding(.leading, 48) }
                Button { open(app) } label: {
                    rowContent(app).padding(10).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 0)
    }

    private func rowContent(_ app: StoreApp) -> some View {
        HStack(spacing: 10) {
            badge(app)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).fontWeight(.semibold)
                Text(app.note).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            status(app.status)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder private func detail(_ app: StoreApp) -> some View {
        Button { selected = nil } label: { Label(tr("Your apps", "Seus apps"), systemImage: "chevron.left") }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
        HStack(spacing: 10) {
            badge(app)
            VStack(alignment: .leading) {
                Text(app.name).fontWeight(.semibold)
                Text(app.note).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            status(app.status)
        }
        .card()
        title(tr("Next step", "Próximo passo"))
        VStack(alignment: .leading, spacing: 8) {
            if let next = app.ready.first {
                Text(tr("Version \(next.version) is processed and waiting for you.",
                        "A versão \(next.version) está processada e esperando você.")).font(.system(size: 12))
                Button { openSubmit(app) } label: {
                    Text(tr("Submit for review…", "Enviar para revisão…"))
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            } else {
                Text(app.status.nextStep).font(.system(size: 12))
            }
            Link(destination: URL(string: "https://appstoreconnect.apple.com/apps")!) {
                Text(tr("Open in App Store Connect", "Abrir no App Store Connect"))
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        if app.status != .draft {
            title(tr("This version's path", "Caminho desta versão"))
            path(app.status)
        }
    }

    private func path(_ current: Status) -> some View {
        let reached = switch current {
        case .draft: -1
        case .waiting: 0
        case .inReview: 1
        case .rejected, .approved, .releasing: 2
        case .live: 3
        }
        let steps = [tr("Submitted", "Enviado"), tr("In review", "Em análise"), current == .rejected ? tr("Rejected", "Recusado") : tr("Approved", "Aprovado"), tr("On the store", "Na loja")]
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(steps.indices, id: \.self) { index in
                let failed = current == .rejected && index == 2
                HStack(spacing: 8) {
                    Image(systemName: index > reached ? "circle" : failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(index > reached ? Color.secondary : failed ? .red : .green)
                    Text(steps[index]).foregroundStyle(index > reached ? .secondary : .primary)
                }
                .font(.system(size: 12))
                .accessibilityElement(children: .combine)
                .accessibilityValue(index > reached ? tr("pending", "pendente") : tr("done", "feito"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func badge(_ app: StoreApp) -> some View {
        Text(app.name.prefix(1))
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(app.color)
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(app.color.opacity(0.18)))
            .accessibilityHidden(true)
    }

    private func status(_ status: Status) -> some View {
        Label(status.label, systemImage: status.symbol)
            .font(.system(size: 11, weight: .medium))
            .imageScale(.small)
            .foregroundStyle(status.color)
            .fixedSize()
    }

    private var footer: some View {
        HStack(spacing: 8) {
            footerButton(tr("Settings", "Ajustes"), "gearshape", action: openSettings)
            footerButton(tr("Quit", "Sair"), "power") { NSApp.terminate(nil) }
        }
        .padding(.top, 4)
    }

    private func footerButton(_ text: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(CardButton(radius: 7, padding: 0))
        .foregroundStyle(.secondary)
    }
}

private func title(_ text: String, count: Int? = nil) -> some View {
    HStack {
        Text(text.uppercased()).kerning(0.5).foregroundStyle(.secondary)
        Spacer()
        if let count { Text("\(count)").foregroundStyle(Color.accentColor) }
    }
    .font(.system(size: 10, weight: .semibold))
    .padding(.top, 6)
}
