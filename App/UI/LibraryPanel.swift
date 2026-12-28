import FoldCore
import SwiftUI

/// Favorites and history: beside the page, in a sheet, or on the tabs screen.
struct LibraryPanel: View {
    @State private var part = LibraryList.Part.favorites

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $part) {
                ForEach(LibraryList.Part.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            LibraryList(part: part)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("libraryPanel")
    }
}

struct LibraryList: View {
    enum Part: String, CaseIterable, Identifiable {
        case favorites = "Favorites", history = "History"
        var id: String { rawValue }
    }

    private struct Day: Identifiable {
        let id: Date
        let pages: [VisitedPage]
    }

    let part: Part
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var renaming: VisitedPage?
    @State private var newName = ""

    private var wanted: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matches(_ page: VisitedPage) -> Bool {
        wanted.isEmpty || page.title.localizedCaseInsensitiveContains(wanted)
            || page.url.absoluteString.localizedCaseInsensitiveContains(wanted)
    }

    private var days: [Day] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: model.library.history.filter(matches)) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { Day(id: $0, pages: grouped[$0] ?? []) }
    }

    var body: some View {
        List {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(part == .history ? "Search history" : "Search favorites", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if part == .history && !model.library.history.isEmpty { clearMenu.padding(.trailing, 4) }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
            if part == .history { history } else { favorites }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .alert("Rename favorite", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let renaming { model.library.renameBookmark(renaming.id, title: newName) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func open(_ url: URL, inNewTab: Bool = false) {
        if inNewTab {
            model.tabs.newTab(url: url, isPrivate: model.tabs.selected.isPrivate, select: true)
            model.screen = nil
        } else {
            model.open(url, inNewTab: false)
        }
        if model.isCompactLayout { model.panel = nil }
    }

    private var clearMenu: some View {
        Menu("Clear") {
            Button("Last hour") { model.library.clearHistory(since: Date().addingTimeInterval(-3600)) }
            Button("Today") { model.library.clearHistory(since: Calendar.current.startOfDay(for: Date())) }
            Button("Everything", role: .destructive) {
                model.library.clearHistory()
                SiteIcons.shared.clear()
            }
        }
        .accessibilityLabel("Clear history")
        .accessibilityIdentifier("clearHistory")
    }

    @ViewBuilder private var history: some View {
        if days.isEmpty {
            Text(wanted.isEmpty ? "Pages you visit show up here." : "Nothing found.").foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
        }
        ForEach(days) { day in
            Section(day.id.formatted(date: .abbreviated, time: .omitted)) {
                ForEach(day.pages) { page in
                    PageRow(title: page.title, url: page.url) { open(page.url) }
                        .contextMenu {
                            Button("Open in new tab", systemImage: "plus.square.on.square") { open(page.url, inNewTab: true) }
                            favoriteButton(page)
                            Button("Delete", systemImage: "trash", role: .destructive) { model.library.deleteHistory(page.id) }
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { model.library.deleteHistory(page.id) }
                        }
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
        }
    }

    private func favoriteButton(_ page: VisitedPage) -> some View {
        let saved = model.library.isBookmarked(page.url)
        return Button(saved ? "Remove from favorites" : "Add to favorites", systemImage: saved ? "star.slash" : "star") {
            model.library.toggleBookmark(url: page.url, title: page.title)
        }
    }

    @ViewBuilder private var favorites: some View {
        let shown = model.library.bookmarks.filter(matches)
        if shown.isEmpty {
            Text(wanted.isEmpty ? "Tap the star in a page's menu to keep it here." : "Nothing found.")
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
        }
        ForEach(shown) { page in
            PageRow(title: page.title, url: page.url) { open(page.url) }
                .contextMenu {
                    Button("Open in new tab", systemImage: "plus.square.on.square") { open(page.url, inNewTab: true) }
                    Button("Rename", systemImage: "pencil") {
                        newName = page.title
                        renaming = page
                    }
                    favoriteButton(page)
                }
                .swipeActions {
                    Button("Remove", systemImage: "star.slash", role: .destructive) {
                        model.library.toggleBookmark(url: page.url, title: page.title)
                    }
                }
                .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
        }
        .onMove(perform: wanted.isEmpty ? { model.library.moveBookmarks(from: $0, to: $1) } : nil)
    }
}
