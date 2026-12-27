import FoldCore
import SwiftUI

struct LibraryScreen: View {
    private enum Part: String, CaseIterable, Identifiable {
        case bookmarks = "Favorites", history = "History"
        var id: String { rawValue }
    }

    private struct Day: Identifiable {
        let id: Date
        let pages: [VisitedPage]
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var part = Part.bookmarks
    @State private var confirmingClear = false

    private var days: [Day] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: model.library.history) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { Day(id: $0, pages: grouped[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                picker
                if part == .history { historyList } else { bookmarkList }
            }
            .navigationTitle("Favorites and history")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { items }
            .confirmationDialog("Clear all history?", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) {
                    model.library.clearHistory()
                    SiteIcons.shared.clear()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var picker: some View {
        Picker("Show", selection: $part) {
            ForEach(Part.allCases) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .pickerStyle(.segmented)
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Clear history", systemImage: "trash") { confirmingClear = true }
                .disabled(model.library.history.isEmpty)
        }
    }

    @ViewBuilder private var historyList: some View {
        if model.library.history.isEmpty {
            Text("No history.").foregroundStyle(.secondary)
        }
        ForEach(days) { day in
            Section(day.id.formatted(date: .abbreviated, time: .omitted)) {
                ForEach(day.pages) { page in
                    PageRow(title: page.title, url: page.url) { model.open(page.url, inNewTab: false) }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                model.library.deleteHistory(page.id)
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder private var bookmarkList: some View {
        if model.library.bookmarks.isEmpty {
            Text("No favorites yet. Add one from the page menu.").foregroundStyle(.secondary)
        }
        ForEach(model.library.bookmarks) { page in
            PageRow(title: page.title, url: page.url) { model.open(page.url, inNewTab: false) }
                .swipeActions {
                    Button("Remove", systemImage: "star.slash", role: .destructive) {
                        model.library.toggleBookmark(url: page.url, title: page.title)
                    }
                }
        }
    }
}
