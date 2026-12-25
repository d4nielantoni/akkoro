import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Passo a passo para conectar a App Store: criar a chave, trazer o arquivo, colar os códigos.

enum ApplePage {
    static let keys = URL(string: "https://appstoreconnect.apple.com/access/integrations/api")!
    static let payments = URL(string: "https://appstoreconnect.apple.com/itc/payments_and_financial_reports")!
}

struct KeyFile: Identifiable, Equatable {
    let url: URL
    var id: URL { url }
    var name: String { url.lastPathComponent }

    /// O arquivo da Apple se chama AuthKey_<Key ID>.p8
    var keyID: String {
        let base = url.deletingPathExtension().lastPathComponent
        return base.hasPrefix("AuthKey_") ? String(base.dropFirst(8)) : ""
    }

    /// Procura só pelo nome, em Downloads e nas pastas que as ferramentas da Apple usam.
    static func search() -> [KeyFile] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Downloads", ".appstoreconnect/private_keys", ".private_keys", "private_keys"]
            .flatMap { (try? FileManager.default.contentsOfDirectory(
                at: home.appending(path: $0), includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
            .filter { $0.lastPathComponent.hasPrefix("AuthKey_") && $0.pathExtension == "p8" }
            .sorted { modified($0) > modified($1) }
            .map(KeyFile.init)
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}

struct SetupView: View {
    let done: (AppleCredentials) -> Void

    @State private var step = 1
    @State private var found: [KeyFile] = []
    @State private var file: KeyFile?
    @State private var privateKey = ""
    @State private var keyID = ""
    @State private var issuerID = ""
    @State private var message: String?
    @State private var dropping = false
    @State private var connecting = false
    private let timer = Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()
    @State private var seen = -1 // última cópia já olhada

    private var issuerOK: Bool { UUID(uuidString: issuerID.trimmingCharacters(in: .whitespacesAndNewlines)) != nil }

    var body: some View {
        Section {
            switch step {
            case 1: create
            case 2: bring
            default: paste
            }
            if let message { Text(message).font(.caption).foregroundStyle(.red) }
        } header: {
            HStack {
                Text([tr("Create a key", "Criar a chave"), tr("Add the file", "Trazer o arquivo"),
                      tr("Copy one code", "Copiar um código")][step - 1])
                Spacer()
                Text("\(step)/3").foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    // MARK: 1

    @ViewBuilder private var create: some View {
        Text(tr("On Apple's page, create a key with the Admin role and download it. Apple allows only one download.",
                "Na página da Apple, crie uma chave com acesso de Administrador e baixe. A Apple só deixa baixar uma vez."))
            .foregroundStyle(.secondary)
        HStack {
            Button(tr("I already have it", "Já tenho")) { step = 2 }
            Spacer()
            Button(tr("Open Apple's page", "Abrir página da Apple")) {
                NSWorkspace.shared.open(ApplePage.keys)
                step = 2
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: 2

    @ViewBuilder private var bring: some View {
        ForEach(found.prefix(4)) { item in
            LabeledContent(item.name) {
                Button(tr("Use", "Usar")) { use(item) }
            }
        }
        VStack(spacing: 8) {
            Image(systemName: "key.horizontal").font(.title2)
            Text(tr("Drop the .p8 file here", "Arraste o arquivo .p8 para cá"))
            Button(tr("Choose file…", "Escolher arquivo…"), action: choose)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 110)
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(dropping ? Color.accentColor : .secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5])))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            use(KeyFile(url: url))
            return true
        } isTargeted: { dropping = $0 }
        HStack {
            Button(tr("Back", "Voltar")) { step = 1 }
            Spacer()
            Button(tr("Search again", "Procurar de novo")) { found = KeyFile.search() }
        }
        .onAppear { found = KeyFile.search() }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "p8") ?? .data]
        panel.showsHiddenFiles = true // chaves costumam ficar em pastas ocultas
        if panel.runModal() == .OK, let url = panel.url { use(KeyFile(url: url)) }
    }

    private func use(_ item: KeyFile) {
        guard let text = try? String(contentsOf: item.url, encoding: .utf8), text.contains("PRIVATE KEY") else {
            message = tr("This file isn't an Apple key.", "Este arquivo não é uma chave da Apple.")
            return
        }
        (file, privateKey, keyID, message) = (item, text, item.keyID, nil)
        step = 3
    }

    // MARK: 3

    @ViewBuilder private var paste: some View {
        LabeledContent(file?.name ?? "") {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
        if file?.keyID.isEmpty ?? false { TextField("Key ID", text: $keyID) } // arquivo renomeado
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Issuer ID")
                if issuerOK { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                Spacer()
                Button(tr("Open Apple's page", "Abrir página da Apple")) { NSWorkspace.shared.open(ApplePage.keys) }
            }
            TextField("Issuer ID", text: $issuerID).labelsHidden().textFieldStyle(.roundedBorder).monospacedDigit()
            Text(tr("Click “Copy” next to it on Apple's page. It fills in here.",
                    "Clique em “Copiar” ao lado dele na página da Apple. Entra aqui sozinho."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .onReceive(timer) { _ in
            let change = NSPasteboard.general.changeCount
            guard change != seen else { return }
            seen = change
            if let copied = Clipboard.issuerID(Clipboard.text) { issuerID = copied }
        }
        HStack {
            Button(tr("Back", "Voltar")) { step = 2 }
            Spacer()
            if connecting { ProgressView().controlSize(.small) }
            Button(tr("Connect", "Conectar"), action: connect)
                .buttonStyle(.borderedProminent)
                .disabled(connecting || !issuerOK || keyID.isEmpty)
        }
    }

    private func connect() {
        let clean = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let credentials = AppleCredentials(issuerID: clean(issuerID), keyID: clean(keyID),
                                           vendorNumber: "", privateKey: privateKey)
        connecting = true
        message = nil
        Task {
            defer { connecting = false }
            do {
                // Só guarda o que a Apple aceitar.
                let token = try AppleStore.token(credentials)
                let answer = try await AppleStore.get("/v1/apps?limit=1", token)
                guard answer.status == 200 else {
                    message = tr("Apple didn't accept it. Check that the Issuer ID and the file are from the same account.",
                                 "A Apple não aceitou. Confira se o Issuer ID e o arquivo são da mesma conta.")
                    return
                }
                try Vault.save(credentials, as: "apple")
                privateKey = ""
                done(credentials)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
