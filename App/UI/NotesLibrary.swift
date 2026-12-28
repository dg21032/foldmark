import FoldCore
import SwiftUI

/// The whole notebook: pages in folders on one side, the page's notes on the other.
/// Closed, the list opens into the page. Not a `NavigationSplitView`: that covers one side with the other
/// when both are asked to be half, and here they should meet on the fold.
struct NotesLibrary: View {
    /// What to narrow the notebook down to, besides words.
    enum Only: String, CaseIterable, Identifiable {
        case highlights = "Highlights", notes = "Written notes", summaries = "Summaries and answers", tasks = "Open to-dos"
        var id: String { rawValue }

        func includes(_ note: Note) -> Bool {
            switch self {
            case .highlights: return note.anchor != nil
            case .notes: return note.kind == .note && !note.text.isEmpty
            case .summaries: return note.kind != .note
            case .tasks: return note.openTasks > 0
            }
        }
    }

    private struct FolderGroup: Identifiable {
        let id: String
        let title: String
        let folder: NoteFolder?
        let pages: [NotedPage]
    }

    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var only: Only?
    @State private var color: HighlightColor?
    @State private var naming = false
    @State private var renaming: NoteFolder?
    @State private var name = ""
    @State private var removing: NotedPage?
    @State private var window = CGSize.zero

    private var isWide: Bool { sizeClass == .regular }
    private var query: String { model.notebookQuery.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isFiltering: Bool { !query.isEmpty || only != nil || color != nil }

    /// Notes that match everything asked for. Nil when nothing is.
    private var matching: Set<UUID>? {
        guard isFiltering else { return nil }
        let found = model.notes.search(query).filter { note in
            (only?.includes(note) ?? true) && (color.map { note.kind == .note && note.color == $0 } ?? true)
                && (!query.hasPrefix("#") || query.dropFirst().contains(" ") || note.tags.contains { $0.hasPrefix(query.dropFirst().lowercased()) })
        }
        return Set(found.map(\.id))
    }

    var body: some View {
        @Bindable var model = model
        let matching = self.matching
        let pages = model.notes.pages.filter { page in
            matching.map { found in page.notes.contains { found.contains($0.id) } } ?? true
        }
        let sidebar = list(groups(of: pages), matching: matching)
            .navigationTitle("Notebook")
            .toolbarTitleDisplayMode(.inline)
            .searchable(text: $model.notebookQuery, prompt: "Search notes and #tags")
            .toolbar { listItems(pages, matching) }
        return Group {
            if isWide {
                HStack(spacing: 0) {
                    NavigationStack { sidebar }
                        .toolbarVerticalBehavior(.disabled) // the column at the edge belongs to the page
                        .frame(width: window.width > window.height ? window.width / 2 : max(290, window.width * 0.42))
                    Divider().ignoresSafeArea()
                    NavigationStack { detail(matching) }
                }
            } else {
                NavigationStack {
                    sidebar.navigationDestination(item: $model.notebookPage) { _ in detail(matching) }
                }
            }
        }
        .background {
            Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { window = $0 }.ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { model.isEditingNote }, set: { _ in })) { NoteEditor() }
        .alert(renaming == nil ? "New folder" : "Rename folder", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { saveFolder() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete every note on this page?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { page in
            Button("Delete \(page.notes.count) notes", role: .destructive) { remove(page) }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier("notebookLibrary")
    }

    // MARK: Pages

    private func groups(of pages: [NotedPage]) -> [FolderGroup] {
        let records = Dictionary(pages.map { ($0.id, model.notes.record(for: $0.key)) }, uniquingKeysWith: { first, _ in first })
        let pinned = pages.filter { records[$0.id]?.isPinned == true }
        let rest = pages.filter { records[$0.id]?.isPinned != true }
        var result: [FolderGroup] = []
        if !pinned.isEmpty { result.append(FolderGroup(id: "pinned", title: "Pinned", folder: nil, pages: pinned)) }
        for folder in model.notes.folders {
            let inside = rest.filter { records[$0.id]?.folderID == folder.id }
            if !inside.isEmpty || !isFiltering {
                result.append(FolderGroup(id: folder.id.uuidString, title: folder.name, folder: folder, pages: inside))
            }
        }
        let loose = rest.filter { records[$0.id]?.folderID == nil }
        if !loose.isEmpty {
            result.append(FolderGroup(id: "loose", title: result.isEmpty ? "Pages" : "Other pages", folder: nil, pages: loose))
        }
        return result
    }

    private func list(_ groups: [FolderGroup], matching: Set<UUID>?) -> some View {
        List {
            if !model.notes.tags.isEmpty {
                tags.listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: isWide ? 16 : 0, bottom: 4, trailing: 0))
            }
            if groups.allSatisfy({ $0.pages.isEmpty }) {
                Text(isFiltering ? "No matching notes." : "Highlight or write something on a page and it shows up here.")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(groups) { group in
                Section(isExpanded: open(group)) {
                    ForEach(group.pages) { page in
                        let chosen = isWide && model.notebookPage == page.key
                        Button { model.notebookPage = page.key } label: {
                            row(page, matching: matching)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(chosen ? [.isSelected] : [])
                            .listRowBackground(chosen ? AnyView(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.primary.opacity(0.09)).padding(.horizontal, 8)) : nil)
                            .contextMenu { pageMenu(page) }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { removing = page }
                            }
                    }
                    if group.pages.isEmpty { Text("Empty").font(.subheadline).foregroundStyle(.secondary) }
                } header: {
                    header(group)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(isWide ? .hidden : .automatic)
    }

    /// Folders stay as they were left. While searching, everything is open.
    private func open(_ group: FolderGroup) -> Binding<Bool> {
        Binding(get: { isFiltering || !model.shutFolders.contains(group.id) },
                set: { if $0 { model.shutFolders.remove(group.id) } else { model.shutFolders.insert(group.id) } })
    }

    @ViewBuilder private func header(_ group: FolderGroup) -> some View {
        if let folder = group.folder {
            Text(group.title)
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { startNaming(folder) }
                    ShareLink("Share folder", item: model.notes.markdown(for: group.pages.flatMap(\.notes)))
                    Button("Remove folder, keep pages", systemImage: "trash", role: .destructive) {
                        withAnimation(.snappy) { model.notes.deleteFolder(folder.id) }
                    }
                }
        } else {
            Text(group.title)
        }
    }

    private var tags: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.notes.tags.prefix(20), id: \.name) { tag in
                    let chosen = query.lowercased() == "#" + tag.name
                    Button { model.notebookQuery = chosen ? "" : "#" + tag.name } label: {
                        Text("#\(tag.name) \(tag.count)")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 11)
                            .frame(height: 32)
                            .foregroundStyle(chosen ? AnyShapeStyle(Color(uiColor: .systemBackground)) : AnyShapeStyle(.primary))
                            .background(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? [.isSelected] : [])
                    .accessibilityIdentifier("tag-\(tag.name)")
                }
            }
        }
    }

    private func row(_ page: NotedPage, matching: Set<UUID>?) -> some View {
        let shown = page.notes.filter { matching?.contains($0.id) ?? true }
        let tasks = shown.reduce(0) { $0 + $1.openTasks }
        let words = shown.first.map { $0.text.isEmpty ? $0.anchor?.exact ?? "" : NoteMarkdown.plain($0.text) } ?? ""
        return HStack(alignment: .top, spacing: 12) {
            SiteIcon(url: page.url)
            VStack(alignment: .leading, spacing: 3) {
                Text(page.title.isEmpty ? page.key.value : page.title).lineLimit(2)
                if isFiltering && !words.isEmpty {
                    Text(words).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 10) {
                    Text(page.url.shownHost ?? "").lineLimit(1)
                    Label("\(shown.count)", systemImage: "note.text").accessibilityLabel("\(shown.count) notes")
                    if tasks > 0 { Label("\(tasks)", systemImage: "circle").accessibilityLabel("\(tasks) to do") }
                }
                .labelStyle(CountStyle())
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private struct CountStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 3) {
                configuration.icon.font(.caption2)
                configuration.title.monospacedDigit()
            }
        }
    }

    @ViewBuilder private func pageMenu(_ page: NotedPage) -> some View {
        let pinned = model.notes.record(for: page.key).isPinned
        Button("Open page", systemImage: "globe") { model.open(page.url, inNewTab: true) }
        Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
            withAnimation(.snappy) { model.notes.setPinned(page: page.key, !pinned) }
        }
        FolderMenu(key: page.key)
        ShareLink("Share notes", item: model.notes.markdown(for: page.notes))
        Button("Delete notes", systemImage: "trash", role: .destructive) { removing = page }
    }

    @ToolbarContentBuilder private func listItems(_ pages: [NotedPage], _ matching: Set<UUID>?) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { model.screen = nil }
                .accessibilityIdentifier("closeNotebook")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu("Filter", systemImage: only == nil && color == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                Picker("Show", selection: $only) {
                    Text("Everything").tag(Only?.none)
                    ForEach(Only.allCases) { Text($0.rawValue).tag(Only?.some($0)) }
                }
                Picker("Color", selection: $color) {
                    Text("Any color").tag(HighlightColor?.none)
                    ForEach(HighlightColor.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(HighlightColor?.some($0)) }
                }
            }
            .accessibilityIdentifier("notebookFilter")
            Button("New folder", systemImage: "folder.badge.plus") { startNaming(nil) }
                .accessibilityIdentifier("newFolder")
            ShareLink(item: model.notes.markdown(for: pages.flatMap(\.notes).filter { matching?.contains($0.id) ?? true })) {
                Label("Export Markdown", systemImage: "square.and.arrow.up")
            }
            .disabled(pages.isEmpty)
        }
    }

    // MARK: One page

    @ViewBuilder private func detail(_ matching: Set<UUID>?) -> some View {
        if let key = model.notebookPage, let page = model.notes.pages.first(where: { $0.key == key }) {
            NotebookPageView(key: key, url: page.url, title: page.title, tab: nil, matching: matching) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.title.isEmpty ? key.value : page.title).font(.system(.title2, design: .serif).bold())
                    Button { model.open(page.url, inNewTab: true) } label: {
                        Text(page.url.shownHost ?? page.url.absoluteString).lineLimit(1)
                    }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    if matching != nil {
                        Text("Showing only what matches.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .id(key)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("New note", systemImage: "square.and.pencil") { model.writeNote(url: page.url, title: page.title) }
                        .accessibilityIdentifier("newNote")
                    Button("Open page", systemImage: "globe") { model.open(page.url, inNewTab: true) }
                }
            }
        } else {
            ContentUnavailableView("Pick a page", systemImage: "note.text",
                                   description: Text("Its notes, highlights and summaries open here."))
        }
    }

    // MARK: Folders

    private func startNaming(_ folder: NoteFolder?) {
        renaming = folder
        name = folder?.name ?? ""
        naming = true
    }

    private func saveFolder() {
        withAnimation(.snappy) {
            if let renaming {
                model.notes.renameFolder(renaming.id, name)
            } else {
                model.notes.addFolder(name)
            }
        }
    }

    private func remove(_ page: NotedPage) {
        withAnimation(.snappy) { page.notes.forEach { model.notes.delete($0.id) } }
        if model.notebookPage == page.key { model.notebookPage = nil }
    }
}
