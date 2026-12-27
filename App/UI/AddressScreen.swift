import FoldCore
import SwiftUI

struct AddressScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var edited = false
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                field
                suggestions
            }
            .navigationTitle("Address")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .task { await start() }
    }

    private var field: some View {
        TextField("Search or enter address", text: $text, selection: $selection)
            .focused($focused)
            .keyboardType(.webSearch)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit { go(text) }
            .onChange(of: text) { old, new in
                if !old.isEmpty && old != new { edited = true }
                if old.isEmpty && !new.isEmpty && new != model.tabs.selected.url?.absoluteString { edited = true }
            }
            .accessibilityIdentifier("addressField")
    }

    /// The text to filter by; the untouched current address filters nothing.
    private var query: String {
        edited ? text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    @ViewBuilder private var suggestions: some View {
        if !query.isEmpty {
            Section {
                Button("Search \(model.searchEngine.name) for “\(query)”", systemImage: "magnifyingglass") {
                    open(model.searchEngine.url(for: query))
                }
            }
        }
        openTabs
        bookmarks
        history
    }

    private func matches(_ title: String, _ url: URL?) -> Bool {
        if query.isEmpty { return true }
        return title.localizedCaseInsensitiveContains(query)
            || (url?.absoluteString.localizedCaseInsensitiveContains(query) ?? false)
    }

    @ViewBuilder private var openTabs: some View {
        let current = model.tabs.selectedID
        let found = model.tabs.tabs.filter { tab in
            tab.id != current && tab.url != nil && tab.isPrivate == model.tabs.selected.isPrivate
                && matches(tab.title, tab.url)
        }
        if !found.isEmpty {
            Section("Open tabs") {
                ForEach(found) { tab in
                    if let url = tab.url {
                        PageRow(title: tab.title, url: url) {
                            model.tabs.select(tab.id)
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var bookmarks: some View {
        let found = model.library.bookmarks.filter { matches($0.title, $0.url) }.prefix(6)
        if !found.isEmpty {
            Section("Bookmarks") {
                ForEach(Array(found)) { page in
                    PageRow(title: page.title, url: page.url) { open(page.url) }
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        let found = query.isEmpty ? [] : model.library.suggestions(for: query, limit: 8)
        if !found.isEmpty {
            Section("History") {
                ForEach(found) { page in
                    PageRow(title: page.title, url: page.url) { open(page.url) }
                }
            }
        }
    }

    private func start() async {
        text = model.tabs.selected.url?.absoluteString ?? ""
        try? await Task.sleep(nanoseconds: 350_000_000)
        focused = true
        try? await Task.sleep(nanoseconds: 100_000_000)
        if !Task.isCancelled && !edited && !text.isEmpty {
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
    }

    private func go(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = AddressParser.destination(for: trimmed, search: model.searchEngine) else { return }
        open(url)
    }

    private func open(_ url: URL) {
        model.tabs.selected.load(url)
        dismiss()
    }
}
