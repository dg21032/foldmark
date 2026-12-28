import FoldCore
import SwiftUI

/// Every page with notes, searchable, with Markdown export.
struct NotesLibrary: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var pages: [NotedPage] {
        let all = model.notes.pages
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return all }
        let found = Set(model.notes.search(trimmed).map { $0.pageKey })
        return all.filter { found.contains($0.key) }
    }

    var body: some View {
        NavigationStack {
            List {
                if pages.isEmpty {
                    Text(query.isEmpty ? "No notes yet." : "No matching notes.")
                        .foregroundStyle(.secondary)
                }
                ForEach(pages) { page in
                    NotedPageSection(page: page)
                }
            }
            .searchable(text: $query, prompt: "Search notes")
            .navigationTitle("All notes")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: model.notes.markdown(for: pages.flatMap { $0.notes })) {
                        Label("Export Markdown", systemImage: "square.and.arrow.up")
                    }
                    .disabled(pages.isEmpty)
                }
            }
        }
    }
}

private struct NotedPageSection: View {
    @Environment(AppModel.self) private var model
    let page: NotedPage

    var body: some View {
        Section {
            PageRow(title: page.title, url: page.url) {
                model.open(page.url, inNewTab: false)
            }
            ForEach(page.notes) { note in
                NoteSummary(note: note)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            model.notes.delete(note.id)
                        }
                    }
            }
        }
    }
}
