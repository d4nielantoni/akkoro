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

        NSApp.mainMenu = mainMenu()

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

    /// Os menus do topo, visíveis com uma janela aberta. Sem o de Editar, copiar e colar não funcionam.
    private func mainMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: key)
        }
        let menu = NSMenu()
        for (title, items) in [
            ("Akkoro", [item(tr("Settings…", "Ajustes…"), #selector(showSettings), ","), .separator(),
                        item(tr("Quit Akkoro", "Encerrar Akkoro"), #selector(NSApplication.terminate(_:)), "q")]),
            (tr("Edit", "Editar"), [item(tr("Undo", "Desfazer"), Selector(("undo:")), "z"), .separator(),
                                    item(tr("Cut", "Recortar"), #selector(NSText.cut(_:)), "x"),
                                    item(tr("Copy", "Copiar"), #selector(NSText.copy(_:)), "c"),
                                    item(tr("Paste", "Colar"), #selector(NSText.paste(_:)), "v"),
                                    item(tr("Select All", "Selecionar tudo"), #selector(NSText.selectAll(_:)), "a")]),
            (tr("Window", "Janela"), [item(tr("Minimize", "Minimizar"), #selector(NSWindow.performMiniaturize(_:)), "m"),
                                      item(tr("Close", "Fechar"), #selector(NSWindow.performClose(_:)), "w")]),
        ] {
            let submenu = NSMenu(title: title)
            items.forEach(submenu.addItem)
            let holder = NSMenuItem()
            holder.submenu = submenu
            menu.addItem(holder)
        }
        return menu
    }

    /// Com uma janela aberta o Akkoro vira um app comum (Dock e ⌘Tab); ao fechar, volta só para a barra de menu.
    private func present(_ window: NSWindow) {
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                               name: NSWindow.willCloseNotification, object: window)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let others = [settingsWindow, submitWindow].compactMap { $0 }
            .contains { $0 !== closing && ($0.isVisible || $0.isMiniaturized) }
        if !others { NSApp.setActivationPolicy(.accessory) }
    }

    /// Abrir o app de novo (Finder, Spotlight ou Dock) mostra a janela.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func showSettings() {
        openSettings()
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
        present(window)
    }

    private func openSettings() {
        closePanel()
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView())
            host.sizingOptions = [] // o tamanho é da janela, que a pessoa pode mudar
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.title = tr("Akkoro Settings", "Ajustes do Akkoro")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.contentMinSize = NSSize(width: 720, height: 500)
            window.setContentSize(NSSize(width: 860, height: 600))
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("AkkoroSettings") // lembra tamanho e lugar
            settingsWindow = window
        }
        if let settingsWindow { present(settingsWindow) }
    }
}
