import AppKit
import Combine
import SwiftUI

@main
enum AkkoroApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // só na barra de menu, sem Dock
        app.run()
    }
}

/// Os seis desenhos que a pessoa pode escolher para a barra de menu.
enum MenuIcon {
    static let key = "menuIcon"
    static let all = [1, 7, 8, 9, 10, 15]
    static let fallback = 8

    static func image(_ number: Int, size: CGFloat = 18) -> NSImage {
        let n = all.contains(number) ? number : fallback
        let url = Bundle.main.url(forResource: "\(n)", withExtension: "png", subdirectory: "MenuIcons")
        let image = url.flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Akkoro")!
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true // o macOS pinta conforme a barra é clara ou escura
        return image
    }

    /// Versão colorida do desenho (deixa de ser "template", senão o macOS ignora a cor).
    static func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        let result = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        result.isTemplate = false
        return result
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var submitWindow: NSWindow?
    private var outsideClick: Any?
    private var escapeKey: Any?
    private var dataChanges: AnyCancellable?
    private var refreshTimer: Timer?
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [MenuIcon.key: MenuIcon.fallback])

        NSApp.mainMenu = Self.editMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "AkkoroStatusItem" // o macOS lembra a posição
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        updateStatusItem()

        // O ícone acompanha os dados, que são buscados ao abrir e a cada 15 minutos.
        dataChanges = StoreData.shared.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }
        StoreData.shared.refresh()
        StoreData.shared.checkForUpdate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { StoreData.shared.checkForUpdate() }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { _ in
            MainActor.assumeIsolated { StoreData.shared.refresh() }
        }

        // Fechamento controlado por nós, para o painel continuar aberto
        // enquanto a pessoa mexe nos Ajustes.
        popover.behavior = .applicationDefined
        popover.animates = true
        let host = NSHostingController(rootView: PanelView(openSettings: { [weak self] in self?.openSettings() },
                                                          openSubmit: { [weak self] in self?.openSubmit($0) }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host

        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                StoreData.shared.vendorChanged()
                self?.updateStatusItem()
            }
        }
    }

    /// Sem este menu, copiar e colar não funcionam nos campos dos Ajustes.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: tr("Edit", "Editar"))
        edit.addItem(withTitle: tr("Cut", "Recortar"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy", "Copiar"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste", "Colar"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select All", "Selecionar tudo"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        return menu
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        // Como um semáforo: a cor diz o que está acontecendo (ver Signal).
        let data = StoreData.shared
        let color = Signal.current(apps: data.apps, hasUpdate: data.release != nil, news: data.news,
                                   robotFailed: Robot().apps().contains { $0.outcome == .failed }).color
        let summary = Signal.summary(apps: data.apps, update: data.release?.version, news: data.news)
        let icon = MenuIcon.image(UserDefaults.standard.integer(forKey: MenuIcon.key))
        button.image = color.map { MenuIcon.tinted(icon, $0) } ?? icon
        button.toolTip = summary
        button.setAccessibilityLabel(summary)
    }

    @objc private func togglePanel() {
        popover.isShown ? closePanel() : showPanel()
    }

    private func showPanel() {
        guard let button = statusItem.button else { return }
        VendorCapture.take() // a pessoa pode ter copiado o número e voltado
        StoreData.shared.refreshIfStale()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        StoreData.shared.news = [] // abriu o painel, a boa notícia foi vista
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }
        escapeKey = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.closePanel() }
            return nil
        }
    }

    private func closePanel() {
        popover.performClose(nil)
        [outsideClick, escapeKey].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        outsideClick = nil
        escapeKey = nil
    }

    private func openSubmit(_ app: StoreApp) {
        guard let credentials = Vault.load(AppleCredentials.self, from: "apple") else { return }
        closePanel()
        submitWindow?.close()
        let view = SubmitView(app: app, api: .live(credentials), close: { [weak self] in self?.submitWindow?.close() })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = tr("Submit for review", "Enviar para revisão")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        submitWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func openSettings() {
        closePanel()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = tr("Akkoro Settings", "Ajustes do Akkoro")
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
