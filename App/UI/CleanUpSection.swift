import FoldCore
import SwiftUI

/// Describe what to hide on this page; the model finds it and you confirm.
struct CleanUpSection: View {
    let tab: BrowserTab
    @Environment(AppModel.self) private var app
    @State private var request = ""
    @State private var unchecked: Set<String> = []

    private var state: AssistantPanelState { app.assistant.panelState }
    private var key: String? { Notebook.key(for: tab) }
    private var busy: Bool { state.running?.mode == .cleanUp && state.running?.key == key }

    var body: some View {
        Section {
            HStack {
                TextField("Sidebar, related stories…", text: $request)
                    .submitLabel(.search)
                    .onSubmit { find() }
                    .accessibilityIdentifier("cleanUpField")
                if busy {
                    ProgressView()
                } else {
                    Button("Find", action: find)
                        .buttonStyle(.borderless)
                        .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || app.assistant.availability != .ready)
                }
            }
            choices
            if let failure = state.failure, failure.mode == .cleanUp, failure.key == key {
                Text(failure.message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Describe what to hide")
        }
    }

    @ViewBuilder private var choices: some View {
        if let key, let found = state.pages[key]?.hideChoices {
            if found.isEmpty {
                Text("Nothing on this page clearly matches.").foregroundStyle(.secondary)
            } else {
                ForEach(found, id: \.selector) { block in
                    Toggle(isOn: Binding(
                        get: { !unchecked.contains(block.selector) },
                        set: { if $0 { unchecked.remove(block.selector) } else { unchecked.insert(block.selector) } }
                    )) {
                        VStack(alignment: .leading) {
                            Text(block.label)
                            Text(block.text).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                Button("Hide these", systemImage: "eye.slash") { hide(found, key: key) }
                    .disabled(found.allSatisfy { unchecked.contains($0.selector) })
            }
        }
    }

    private func find() {
        let wanted = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, let key, app.assistant.availability == .ready else { return }
        let (tab, assistant, state) = (self.tab, app.assistant, self.state)
        unchecked = []
        state.start(key: key, mode: .cleanUp) { _ in
            let article = try await PageAssistant.readPage(tab)
            guard article.access != .paid, let url = tab.url, Notebook.key(for: tab) == key else { throw AssistantError.noPage }
            let outline = await tab.pageOutline()
            try Task.checkCancellation()
            let chosen = try await assistant.blocksToHide(wanted, in: outline)
            try Task.checkCancellation()
            guard Notebook.key(for: tab) == key else { throw AssistantError.noPage }
            state.save(key: key, tab: tab, url: url, article: article) { $0.hideChoices = chosen }
        }
    }

    private func hide(_ blocks: [PageBlock], key: String) {
        guard key == self.key, let host = tab.url?.host else { return }
        for block in blocks where !unchecked.contains(block.selector) {
            // Rules from private tabs go when the tab does.
            if tab.isPrivate {
                app.features.addTemporaryRule(selector: block.selector, label: block.label, host: host)
            } else {
                app.features.addRule(selector: block.selector, label: block.label, host: host)
            }
        }
        tab.applyFeatureRules()
        state.pages[key]?.hideChoices = nil
        request = ""
    }
}
