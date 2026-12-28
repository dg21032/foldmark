import FoldCore
import SwiftUI

/// The whole notebook: pages by site and topic, or by folder, on one side, the page's notes on the other.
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

    /// One line of the tree.
    private enum Row: Identifiable {
        case group(NoteGroup, depth: Int, open: Bool)
        case page(NotedPage, depth: Int)

        var id: String {
            switch self {
            case .group(let group, _, _): return "group " + group.id
            case .page(let page, _): return "page " + page.id
            }
        }
    }

    /// What the name being typed is for.
    private enum Naming: Equatable {
        case folder(in: UUID?), folderName(UUID), topic(NoteGroup), newTopic(NotedPage)

        var title: String {
            switch self {
            case .folder(let parent): return parent == nil ? "New folder" : "New folder inside"
            case .folderName: return "Rename folder"
            case .topic: return "Rename group"
            case .newTopic: return "New group"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var only: Only?
    @State private var color: HighlightColor?
    @State private var naming = Naming.folder(in: nil)
    @State private var isNaming = false
    @FocusState private var nameFocused: Bool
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
        let sidebar = list(pages, matching: matching)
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
        // Drawn here because a system alert closes itself when the keyboard comes up.
        .overlay { if isNaming { namingCard.transition(.opacity) } }
        .confirmationDialog("Delete every note on this page?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { page in
            Button("Delete \(page.notes.count) notes", role: .destructive) { remove(page) }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier("notebookLibrary")
    }

    // MARK: Pages

    private func isPinned(_ page: NotedPage) -> Bool { model.notes.record(for: page.key).isPinned }

    /// The tree as lines, leaving out what is inside anything shut. While searching, everything is open.
    private func rows(_ groups: [NoteGroup], depth: Int = 0) -> [Row] {
        groups.flatMap { group -> [Row] in
            let open = isFiltering || !model.shutFolders.contains(group.id)
            let line = Row.group(group, depth: depth, open: open)
            guard open else { return [line] }
            return [line] + rows(group.groups, depth: depth + 1) + group.pages.map { Row.page($0, depth: depth + 1) }
        }
    }

    private func list(_ pages: [NotedPage], matching: Set<UUID>?) -> some View {
        @Bindable var model = model
        let pinned = pages.filter(isPinned)
        let rest = pages.filter { !isPinned($0) }
        let byFolder = model.notebookShowsFolders
        let tree = byFolder ? model.notes.folderGroups(of: rest, includingEmpty: !isFiltering) : model.notes.siteGroups(of: rest)
        return List {
            Section {
                Picker("Arrange by", selection: $model.notebookShowsFolders) {
                    Text("Sites").tag(false)
                    Text("Folders").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("notebookBy")
                if !model.notes.tags.isEmpty { tags }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: isWide ? 16 : 0, bottom: 4, trailing: isWide ? 16 : 0))
            if pages.isEmpty {
                Text(isFiltering ? "No matching notes." : "Highlight or write something on a page and it shows up here.")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            if !pinned.isEmpty {
                Section("Pinned") { ForEach(pinned) { pageRow($0, depth: 0, matching: matching) } }
            }
            if !tree.groups.isEmpty {
                Section {
                    ForEach(rows(tree.groups)) { row in
                        switch row {
                        case .group(let group, let depth, let open): groupRow(group, depth: depth, open: open)
                        case .page(let page, let depth): pageRow(page, depth: depth, matching: matching)
                        }
                    }
                }
            }
            if !tree.loose.isEmpty {
                Section(byFolder ? "Not in a folder" : "Other sites") {
                    ForEach(tree.loose) { pageRow($0, depth: 0, matching: matching) }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(isWide ? .hidden : .automatic)
        .environment(\.defaultMinListRowHeight, 40)
        .animation(.snappy, value: model.shutFolders)
    }

    private func indent(_ depth: Int) -> CGFloat { CGFloat(min(depth, 5)) * 18 }

    private var rowInsets: EdgeInsets { EdgeInsets(top: 1, leading: 16, bottom: 1, trailing: 12) }

    /// One line, since the groups above already say where it is from.
    private func nestedRow(_ page: NotedPage) -> some View {
        let tasks = page.notes.reduce(0) { $0 + $1.openTasks }
        return HStack(spacing: 10) {
            if model.notebookShowsFolders { SiteIcon(url: page.url, size: 22) }
            Text(page.title.isEmpty ? page.key.value : page.title).font(.subheadline).lineLimit(2)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                if tasks > 0 { Label("\(tasks)", systemImage: "circle").accessibilityLabel("\(tasks) to do") }
                Label("\(page.notes.count)", systemImage: "note.text").accessibilityLabel("\(page.notes.count) notes")
            }
            .labelStyle(CountStyle())
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    private func groupRow(_ group: NoteGroup, depth: Int, open: Bool) -> some View {
        Button {
            if open { model.shutFolders.insert(group.id) } else { model.shutFolders.remove(group.id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 0 : -90))
                    .frame(width: 14)
                if group.folderID != nil {
                    Image(systemName: "folder").foregroundStyle(.tint)
                } else if group.path.isEmpty, let page = group.placed.first?.page {
                    SiteIcon(url: page.url, size: 22)
                }
                Text(group.title).font(depth == 0 ? .headline : .subheadline.weight(.semibold)).lineLimit(1)
                Text(verbatim: "\(group.count)").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 0)
            }
            .padding(.leading, indent(depth))
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(rowInsets)
        .contextMenu { groupMenu(group) }
        .dropDestination(for: String.self) { items, _ in drop(items, on: group) }
        .accessibilityLabel("\(group.title), \(group.count) pages")
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier("group-\(group.title)")
    }

    private func pageRow(_ page: NotedPage, depth: Int, matching: Set<UUID>?) -> some View {
        let chosen = isWide && model.notebookPage == page.key
        return Button { model.notebookPage = page.key } label: {
            Group {
                if depth > 0 && !isFiltering { nestedRow(page) } else { row(page, isNested: depth > 0, matching: matching) }
            }
                .padding(.leading, depth > 0 ? indent(depth) + 4 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
        .listRowBackground(chosen ? AnyView(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.primary.opacity(0.09)).padding(.horizontal, 8)) : nil)
        .listRowSeparator(.hidden)
        .listRowInsets(rowInsets)
        .contextMenu { pageMenu(page) }
        .draggable("page " + page.id)
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { removing = page }
        }
    }

    /// Pages can go to any folder, and to any group of their own site.
    private func drop(_ items: [String], on group: NoteGroup) -> Bool {
        guard let id = items.first, id.hasPrefix("page "),
              let page = model.notes.pages.first(where: { $0.id == id.dropFirst(5) }) else { return false }
        if let folder = group.folderID {
            withAnimation(.snappy) { model.notes.setFolder(folder, for: page.key) }
            return true
        }
        guard group.site == NoteGroup.siteKey(of: page) else { return false }
        withAnimation(.snappy) { model.notes.setGroup(group.path, for: page.key) }
        return true
    }

    @ViewBuilder private func groupMenu(_ group: NoteGroup) -> some View {
        if let folder = group.folderID {
            Button("New folder inside", systemImage: "folder.badge.plus") { start(.folder(in: folder)) }
            Button("Rename", systemImage: "pencil") { start(.folderName(folder), group.title) }
            let others = model.notes.folders.filter { other in !group.all.contains { $0.folderID == other.id } }
            Menu("Move to", systemImage: "folder") {
                Button("Top level") { withAnimation(.snappy) { model.notes.moveFolder(folder, into: nil) } }
                ForEach(others) { other in
                    Button(model.notes.folderTitle(other)) { withAnimation(.snappy) { model.notes.moveFolder(folder, into: other.id) } }
                }
            }
        } else if !group.path.isEmpty {
            Button("Rename", systemImage: "pencil") { start(.topic(group), group.title) }
        }
        ShareLink("Share notes", item: model.notes.markdown(for: group.placed.flatMap(\.page.notes)))
        Button("Close everything inside", systemImage: "rectangle.compress.vertical") {
            model.shutFolders.formUnion(group.all.dropFirst().map(\.id))
        }
        Button("Open everything inside", systemImage: "rectangle.expand.vertical") {
            model.shutFolders.subtract(group.all.map(\.id))
        }
        if let folder = group.folderID {
            Button("Remove folder, keep pages", systemImage: "trash", role: .destructive) {
                withAnimation(.snappy) { model.notes.deleteFolder(folder) }
            }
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

    private func row(_ page: NotedPage, isNested: Bool, matching: Set<UUID>?) -> some View {
        let shown = page.notes.filter { matching?.contains($0.id) ?? true }
        let tasks = shown.reduce(0) { $0 + $1.openTasks }
        let words = shown.first.map { $0.text.isEmpty ? $0.anchor?.exact ?? "" : NoteMarkdown.plain($0.text) } ?? ""
        return HStack(alignment: .top, spacing: 12) {
            // Inside a group the site is already named above.
            if !isNested || model.notebookShowsFolders { SiteIcon(url: page.url, size: isNested ? 24 : 32) }
            VStack(alignment: .leading, spacing: 3) {
                Text(page.title.isEmpty ? page.key.value : page.title).lineLimit(2)
                if isFiltering && !words.isEmpty {
                    Text(words).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 10) {
                    if !isNested || model.notebookShowsFolders { Text(page.url.shownHost ?? "").lineLimit(1) }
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
        topicMenu(page)
        ShareLink("Share notes", item: model.notes.markdown(for: page.notes))
        Button("Delete notes", systemImage: "trash", role: .destructive) { removing = page }
    }

    /// Where a page sits within its site. It finds its own place unless someone picks one.
    private func topicMenu(_ page: NotedPage) -> some View {
        let site = NoteGroup.siteKey(of: page)
        let same = model.notes.pages.filter { NoteGroup.siteKey(of: $0) == site }
        let topics = model.notes.siteGroups(of: same).groups.flatMap(\.all).filter { !$0.path.isEmpty }
        return Menu("Group on this site", systemImage: "list.bullet.indent") {
            ForEach(topics) { topic in
                Button(topic.path.joined(separator: " / ")) { withAnimation(.snappy) { model.notes.setGroup(topic.path, for: page.key) } }
            }
            Button("New group", systemImage: "plus") { start(.newTopic(page)) }
            if model.notes.record(for: page.key).groupPath != nil {
                Button("Automatic", systemImage: "wand.and.stars") { withAnimation(.snappy) { model.notes.setGroup(nil, for: page.key) } }
            }
        }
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
            Button("New folder", systemImage: "folder.badge.plus") {
                model.notebookShowsFolders = true
                start(.folder(in: nil))
            }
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
                    trail(to: page)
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

    /// "Wikipedia › Bird › Owl", above the page's title.
    @ViewBuilder private func trail(to page: NotedPage) -> some View {
        let tree = model.notebookShowsFolders ? model.notes.folderGroups(of: model.notes.pages, includingEmpty: false).groups
            : model.notes.siteGroups(of: model.notes.pages).groups
        let steps = tree.flatMap(\.all).filter { group in group.placed.contains { $0.page.id == page.id } }
        if !steps.isEmpty {
            Text(steps.map(\.title).joined(separator: " › "))
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityLabel("In " + steps.map(\.title).joined(separator: ", "))
                .accessibilityIdentifier("notebookTrail")
        }
    }

    // MARK: Folders

    private var namingCard: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {} // a stray tap must not throw the name away
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) {
                Text(naming.title).font(.headline)
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .onSubmit { saveName() }
                    .accessibilityIdentifier("folderName")
                if case .newTopic = naming {
                    Text("Use / for a group inside a group, like Birds / Owls.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Cancel") { stopNaming() }.buttonStyle(.bordered)
                    Spacer()
                    Button("Save") { saveName() }
                        .buttonStyle(.borderedProminent)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("saveName")
                }
            }
            .padding(20)
            .frame(maxWidth: 340)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .task { nameFocused = true }
    }

    private func start(_ value: Naming, _ current: String = "") {
        name = current
        naming = value
        withAnimation(.easeOut(duration: 0.15)) { isNaming = true }
    }

    private func stopNaming() {
        nameFocused = false
        withAnimation(.easeOut(duration: 0.15)) { isNaming = false }
    }

    private func saveName() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return stopNaming() }
        stopNaming()
        withAnimation(.snappy) {
            switch naming {
            case .folder(let parent): model.notes.addFolder(name, in: parent)
            case .folderName(let id): model.notes.renameFolder(id, name)
            case .topic(let group): model.notes.renameGroup(group, to: name)
            case .newTopic(let page):
                let path = name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if !path.isEmpty { model.notes.setGroup(path, for: page.key) }
            }
        }
    }

    private func remove(_ page: NotedPage) {
        withAnimation(.snappy) { page.notes.forEach { model.notes.delete($0.id) } }
        if model.notebookPage == page.key { model.notebookPage = nil }
    }
}
