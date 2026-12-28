import FoldCore
import SwiftUI

/// Covers the page while the address bar is being edited: favorites first, matches once you type.
struct AddressSuggestions: View {
    let tab: BrowserTab
    @Environment(AppModel.self) private var model
    @State private var searches: [String] = []

    /// The untouched current address filters nothing.
    private var query: String {
        model.addressEdited ? model.addressText.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    var body: some View {
        Group {
            if query.isEmpty {
                StartContent(tab: tab)
            } else {
                matches
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Paper())
        .task(id: query) { await suggest() }
        .accessibilityIdentifier("suggestions")
    }

    private var matches: some View {
        List {
            Section {
                direct
                ForEach(searches, id: \.self) { term in
                    SearchRow(term: term) { model.go(to: model.searchEngine.url(for: term)) }
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            openTabs
            notes
            pages
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .frame(maxWidth: model.activeFold.map { $0.lowerBound } ?? 680)
        .frame(maxWidth: .infinity, alignment: model.activeFold == nil ? .center : .leading)
    }

    /// What pressing Go will do.
    @ViewBuilder private var direct: some View {
        if let url = AddressParser.destination(for: query, search: model.searchEngine) {
            if SearchEngine.terms(in: url) == query {
                SearchRow(term: query, detail: "\(model.searchEngine.name) search") { model.go(to: url) }
            } else {
                PageRow(title: query, url: url) { model.go(to: url) }
            }
        }
    }

    @ViewBuilder private var openTabs: some View {
        let found = model.tabs.tabs.filter { other in
            other.id != tab.id && other.isPrivate == tab.isPrivate && other.url != nil
                && (other.title.localizedCaseInsensitiveContains(query)
                    || (other.url?.shownHost ?? "").localizedCaseInsensitiveContains(query))
        }
        if !found.isEmpty {
            Section("Open tabs") {
                ForEach(found.prefix(3)) { other in
                    if let url = other.url {
                        PageRow(title: other.title, url: url) {
                            model.endAddressEditing()
                            model.tabs.select(other.id)
                        }
                    }
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    /// What you wrote or highlighted, wherever it was.
    @ViewBuilder private var notes: some View {
        let found = tab.isPrivate ? [] : Array(model.notes.search(query).prefix(3))
        if !found.isEmpty {
            Section("Notebook") {
                ForEach(found) { note in
                    Button {
                        model.go(to: note.pageURL)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            NoteSummary(note: note)
                            Text(note.pageTitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                .padding(.leading, 16)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder private var pages: some View {
        let found = model.library.suggestions(for: query, limit: 6)
        if !found.isEmpty {
            Section("Favorites and history") {
                ForEach(found) { page in
                    PageRow(title: page.title, url: page.url) { model.go(to: page.url) }
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    /// Asks the chosen search engine, unless this is a private tab, an address, or switched off.
    private func suggest() async {
        let asked = query
        guard asked.count > 1, !tab.isPrivate, model.showsSearchSuggestions, !AppModel.isDemo,
              SearchSuggestions.isSafeToSend(asked),
              let url = AddressParser.destination(for: asked, search: model.searchEngine),
              SearchEngine.terms(in: url) == asked else {
            searches = []
            return
        }
        try? await Task.sleep(nanoseconds: 180_000_000)
        if Task.isCancelled { return }
        let found = await SearchSuggestions.fetch(asked, engine: model.searchEngine)
        if !Task.isCancelled {
            searches = Array(found.filter { $0.caseInsensitiveCompare(asked) != .orderedSame }.prefix(5))
        }
    }
}

private struct SearchRow: View {
    let term: String
    var detail: String?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(term).lineLimit(1)
                        if let detail {
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if detail == nil {
                Button("Edit this search", systemImage: "arrow.up.left") {
                    AppModel.shared.addressText = term + " "
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 32)
            }
        }
    }
}
