import AppKit
import SwiftUI

/// Ajustes → Mensagens: os textos prontos e qual é o padrão.
struct MessagesView: View {
    @State private var messages = MessageStore.all
    @State private var selected = MessageStore.preferred(for: nil)?.id ?? ""
    @State private var preferred = MessageStore.preferred(for: nil)?.id ?? ""
    @State private var language = "en"
    @State private var note: String?

    private var index: Int? { messages.firstIndex { $0.id == selected } }

    var body: some View {
        Form {
            Section(tr("Saved messages", "Mensagens salvas")) {
                Picker(tr("Message", "Mensagem"), selection: $selected) {
                    ForEach(messages) { Text($0.name + ($0.id == preferred ? " ★" : "")).tag($0.id) }
                }
                HStack {
                    Button(tr("New", "Nova"), action: add)
                    Button(tr("Delete", "Apagar"), role: .destructive, action: remove).disabled(messages.count < 2)
                    Spacer()
                    Button(tr("Use as default", "Usar como padrão")) {
                        preferred = selected
                        MessageStore.setPreferred(selected)
                    }
                    .disabled(selected == preferred)
                }
            }
            if let index {
                Section {
                    TextField(tr("Name", "Nome"), text: $messages[index].name)
                    Picker(tr("Language", "Idioma"), selection: $language) {
                        Text("English").tag("en")
                        Text("Português").tag("pt")
                        Text("Español").tag("es")
                    }
                    .pickerStyle(.segmented)
                    TextEditor(text: Binding(get: { messages[index].texts[language] ?? "" },
                                             set: { messages[index].texts[language] = $0 }))
                        .font(.body)
                        .frame(height: 90)
                        .accessibilityLabel(tr("Message text", "Texto da mensagem"))
                    Button(tr("Import from a notes file…", "Importar de um arquivo de notas…"), action: importNotes)
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: messages) { _, now in MessageStore.all = now } // salva sozinho
    }

    private func add() {
        let message = Message(name: tr("New message", "Nova mensagem"), texts: [:])
        messages.append(message)
        selected = message.id
    }

    private func remove() {
        messages.removeAll { $0.id == selected }
        selected = messages.first?.id ?? ""
    }

    private func importNotes() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let index,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let found = Message.texts(fromNotes: text)
        if found.isEmpty {
            note = tr("No language table found in this file.", "Não achei a tabela de idiomas neste arquivo.")
        } else {
            messages[index].texts.merge(found) { _, new in new }
            note = tr("Imported.", "Importado.")
        }
    }
}
