import SwiftUI

/// Janela "Enviar para revisão": escolher o texto, conferir e enviar.
struct SubmitView: View {
    let app: StoreApp
    let api: StoreAPI
    let close: () -> Void

    private enum Phase: Equatable {
        case loading, writing, confirming, sending(SubmitStep), done, failed(String)
    }

    @State private var phase = Phase.loading
    @State private var candidateID = ""
    @State private var listing = StoreListing(locales: [], last: [:])
    @State private var texts: [String: String] = [:]
    @State private var chosen = ""
    @State private var language = "en"
    @State private var automatic = true
    @State private var saved = MessageStore.all

    private var candidate: Candidate? { app.ready.first { $0.id == candidateID } ?? app.ready.first }
    private var missing: [String] {
        guard candidate?.isFirstRelease == false else { return [] }
        return listing.languages.filter { (texts[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    private var tooLong: Bool { texts.values.contains { $0.count > 4000 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            switch phase {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .writing: writing
            case .confirming: confirming
            case .sending(let step): sending(step)
            case .done: result("checkmark.circle.fill", .green, tr("Sent to Apple", "Enviado para a Apple"),
                               tr("It's now waiting for review.", "Agora está na fila de análise."))
            case .failed(let why): failure(why)
            }
        }
        .padding(20)
        .frame(width: 460, height: 500, alignment: .topLeading)
        .task(id: candidate?.id) { await load() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(app.name).font(.title3.weight(.semibold))
                Text(candidate.map { "\($0.platformName) · \($0.version) (\($0.build))" } ?? "").foregroundStyle(.secondary)
            }
            Spacer()
            if app.ready.count > 1, phase == .writing {
                Picker(tr("Build", "Envio"), selection: $candidateID) {
                    ForEach(app.ready) { Text("\($0.platformName) \($0.version) (\($0.build))").tag($0.id) }
                }
                .labelsHidden().fixedSize()
            }
        }
    }

    @ViewBuilder private var writing: some View {
        if candidate?.needsEncryptionAnswer == true {
            Label(tr("Apple still needs your answer about encryption for this build. Answer it in App Store Connect.",
                     "A Apple ainda espera a sua resposta sobre criptografia neste envio. Responda no App Store Connect."),
                  systemImage: "exclamationmark.triangle.fill")
            Spacer()
            HStack {
                Button(tr("Cancel", "Cancelar"), action: close)
                Spacer()
                Link(tr("Open App Store Connect", "Abrir o App Store Connect"),
                     destination: URL(string: "https://appstoreconnect.apple.com/apps/\(app.id)")!)
            }
        } else {
            if candidate?.isFirstRelease == true {
                Text(tr("First release: there's no “What's new” to write.", "Primeira versão: não há “O que há de novo” para escrever."))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                Text(tr("What's new", "Novidades")).font(.headline)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(saved) { message in chip(message.name, on: chosen == message.id) { use(message.texts, id: message.id) } }
                        if !listing.last.isEmpty {
                            chip(tr("Last version", "Versão anterior"), on: chosen == "last") { use(listing.last, id: "last") }
                        }
                    }
                }
                .scrollIndicators(.never)
                HStack {
                    ForEach(listing.languages, id: \.self) { code in
                        chip(name(code) + (missing.contains(code) ? "" : " ✓"), on: language == code) { language = code }
                    }
                }
                TextEditor(text: Binding(get: { texts[language] ?? "" }, set: { texts[language] = $0; chosen = "" }))
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    .accessibilityLabel(tr("What's new, \(name(language))", "Novidades, \(name(language))"))
                if !missing.isEmpty {
                    Text(tr("Write the text for: ", "Escreva o texto em: ") + missing.map(name).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.orange)
                }
                if tooLong { Text(tr("Apple's limit is 4000 characters.", "O limite da Apple é 4000 letras.")).font(.caption).foregroundStyle(.red) }
            }
            Picker(tr("After approval", "Depois de aprovado"), selection: $automatic) {
                Text(tr("Release automatically", "Publicar sozinho")).tag(true)
                Text(tr("I'll release it", "Eu publico")).tag(false)
            }
            .pickerStyle(.segmented)
            HStack {
                Button(tr("Cancel", "Cancelar"), action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button(tr("Review and submit", "Conferir e enviar")) { phase = .confirming }
                    .buttonStyle(.borderedProminent)
                    .disabled(!missing.isEmpty || tooLong)
            }
        }
    }

    @ViewBuilder private var confirming: some View {
        Text(tr("Send \(app.name) \(candidate?.version ?? "") to Apple?", "Enviar \(app.name) \(candidate?.version ?? "") para a Apple?"))
            .font(.headline)
        VStack(spacing: 8) {
            row(tr("Build", "Envio"), candidate?.build ?? "")
            if candidate?.isFirstRelease == false { row(tr("Languages", "Idiomas"), listing.languages.map(name).joined(separator: ", ")) }
            row(tr("After approval", "Depois de aprovado"),
                automatic ? tr("Release automatically", "Publicar sozinho") : tr("I'll release it", "Eu publico"))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.secondary.opacity(0.1)))
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if candidate?.isFirstRelease == false {
                    ForEach(listing.languages, id: \.self) { code in
                        Text(name(code)).font(.caption.weight(.semibold))
                        Text(texts[code] ?? "").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack {
            Button(tr("Back", "Voltar")) { phase = .writing }
            Spacer()
            Button(tr("Submit to Apple", "Enviar para a Apple")) { Task { await submit() } }
                .buttonStyle(.borderedProminent)
        }
    }

    private func sending(_ current: SubmitStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(SubmitStep.allCases, id: \.self) { step in
                HStack {
                    if step == current { ProgressView().controlSize(.small).frame(width: 16) }
                    else { Image(systemName: step.rawValue < current.rawValue ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(step.rawValue < current.rawValue ? .green : .secondary).frame(width: 16) }
                    Text(step.label)
                }
            }
            Spacer()
            Text(tr("Don't close the app.", "Não feche o app.")).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func result(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(color)
            Text(title).font(.title3.weight(.semibold))
            Text(text).foregroundStyle(.secondary)
            Button(tr("Done", "Pronto"), action: close).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failure(_ why: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(tr("Not sent", "Não foi enviado"), systemImage: "xmark.circle.fill").font(.headline).foregroundStyle(.red)
            ScrollView { Text(why).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            Text(tr("Fix it and try again: nothing is created twice.", "Corrija e tente de novo: nada é criado em dobro."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(tr("Close", "Fechar"), action: close)
                Link(tr("Open App Store Connect", "Abrir o App Store Connect"),
                     destination: URL(string: "https://appstoreconnect.apple.com/apps/\(app.id)")!)
                Spacer()
                Button(tr("Try again", "Tentar de novo")) { phase = .writing }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(on ? Color.accentColor.opacity(0.3) : .secondary.opacity(0.15)))
                .overlay(Capsule().strokeBorder(on ? Color.accentColor : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }

    private func name(_ code: String) -> String {
        (appLocale.localizedString(forLanguageCode: code) ?? code).capitalized(with: appLocale)
    }

    private func use(_ source: [String: String], id: String) {
        chosen = id
        texts = source.filter { listing.languages.contains($0.key) }
    }

    private func load() async {
        guard let candidate else { return }
        phase = .loading
        do {
            listing = try await StoreListing.load(candidate, api: api)
            language = listing.languages.first ?? "en"
            if let message = MessageStore.preferred(for: app.id) { use(message.texts, id: message.id) }
            phase = .writing
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func submit() async {
        guard let candidate else { return }
        phase = .sending(.check)
        if !chosen.isEmpty, chosen != "last" { MessageStore.setPreferred(chosen, for: app.id) }
        do {
            try await Submission.run(candidate, notes: texts, automatic: automatic, api: api) { step in
                await MainActor.run { phase = .sending(step) }
            }
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
        StoreData.shared.refresh()
    }
}
