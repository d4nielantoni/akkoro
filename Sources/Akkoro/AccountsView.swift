import AppKit
import SwiftUI
import UniformTypeIdentifiers

private func chooseFile(_ types: [UTType]) -> (name: String, data: Data)? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = types
    panel.allowsMultipleSelection = false
    panel.showsHiddenFiles = true // chaves costumam ficar em pastas ocultas
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    guard let data = try? Data(contentsOf: url) else { return nil }
    return (url.deletingPathExtension().lastPathComponent, data)
}

struct AccountsView: View {
    var body: some View {
        Form {
            AppleAccount() // Google Play fica para depois
        }
        .formStyle(.grouped)
    }
}

private struct AppleAccount: View {
    @State private var saved = Vault.load(AppleCredentials.self, from: "apple")
    @AppStorage(Vendor.key) private var storedVendor = ""
    @State private var checks: [Check] = []
    @State private var busy = false

    var body: some View {
        if let saved {
            Section("App Store") {
                LabeledContent(tr("Saved key", "Chave guardada"), value: saved.keyID)
                if storedVendor.isEmpty {
                    VendorCard() // abre a página da Apple e preenche ao copiar
                } else {
                    TextField(tr("Vendor number", "Número de fornecedor"), text: $storedVendor)
                        .onSubmit { StoreData.shared.refresh() }
                }
                HStack {
                    Button(tr("Test again", "Testar de novo")) { run(saved) }.disabled(busy)
                    Button(tr("Remove", "Remover"), role: .destructive) {
                        Vault.delete("apple")
                        storedVendor = ""
                        self.saved = nil
                        checks = []
                        StoreData.shared.refresh()
                    }
                    if busy { ProgressView().controlSize(.small) }
                }
                Results(checks: checks)
            }
        } else {
            SetupView { credentials in
                saved = credentials
                StoreData.shared.refresh()
                run(credentials)
            }
        }
    }

    private func run(_ credentials: AppleCredentials) {
        busy = true
        checks = []
        Task {
            let result = await AppleStore.test(credentials)
            // A conta pode ter sido removida ou trocada durante o teste.
            if saved?.keyID == credentials.keyID { checks = result }
            busy = false
        }
    }
}

private struct GoogleAccount: View {
    @State private var saved = Vault.load(GoogleCredentials.self, from: "google")
    @State private var email = ""
    @State private var privateKey = ""
    @State private var bucket = ""
    @State private var checks: [Check] = []
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        Section("Google Play") {
            if let saved {
                LabeledContent(tr("Saved account", "Conta guardada"), value: saved.clientEmail)
                HStack {
                    Button(tr("Test again", "Testar de novo")) { run(saved) }.disabled(busy)
                    Button(tr("Remove", "Remover"), role: .destructive) {
                        Vault.delete("google")
                        self.saved = nil
                        checks = []
                    }
                    if busy { ProgressView().controlSize(.small) }
                }
            } else {
                Text(tr("Create a service account in Google Cloud, download its .json key and invite its e-mail in Play Console (Users and permissions). The reports folder is under Download reports → Copy Cloud Storage URI.", "Crie uma conta de serviço no Google Cloud, baixe a chave .json e convide o e-mail dela no Play Console (Usuários e permissões). A pasta de relatórios aparece em Baixar relatórios → Copiar URI do Cloud Storage."))
                    .font(.caption).foregroundStyle(.secondary)
                TextField(tr("Reports folder (gs://pubsite_…)", "Pasta de relatórios (gs://pubsite_…)"), text: $bucket)
                HStack {
                    Button(privateKey.isEmpty ? tr("Choose .json file…", "Escolher arquivo .json…") : tr("File chosen ✓", "Arquivo escolhido ✓")) {
                        guard let data = chooseFile([.json])?.data else { return }
                        do {
                            (email, privateKey) = try GoogleCredentials.read(data)
                            message = nil
                        } catch {
                            message = error.localizedDescription
                        }
                    }
                    Spacer()
                    Button(tr("Save and test", "Guardar e testar"), action: save).disabled(busy || privateKey.isEmpty)
                }
            }
            if let message { Text(message).foregroundStyle(.red) }
            Results(checks: checks)
        }
    }

    private func save() {
        let credentials = GoogleCredentials(clientEmail: email, privateKey: privateKey,
                                            bucket: bucket.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            _ = try GooglePlay.assertion(credentials)
            try Vault.save(credentials, as: "google")
            saved = credentials
            privateKey = ""
            message = nil
            run(credentials)
        } catch {
            message = error.localizedDescription
        }
    }

    private func run(_ credentials: GoogleCredentials) {
        busy = true
        checks = []
        Task {
            checks = await GooglePlay.test(credentials)
            busy = false
        }
    }
}

private struct Results: View {
    let checks: [Check]

    var body: some View {
        ForEach(checks) { check in
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: check.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(check.ok ? .green : .red)
                    .accessibilityLabel(check.ok ? tr("Worked", "Funcionou") : tr("Failed", "Falhou"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(check.title).fontWeight(.medium)
                    if !check.ok {
                        Text(check.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
        }
    }
}
