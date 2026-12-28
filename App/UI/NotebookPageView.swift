import FoldCore
import SwiftUI

/// One page of the notebook in sections that fold shut, with a row of them on top to jump by.
/// Used beside the page and in the full notebook.
struct NotebookPageView<Top: View>: View {
    let key: PageKey
    let url: URL
    let title: String
    let tab: BrowserTab?
    /// Only these notes, while something is searched for.
    var matching: Set<UUID>?
    @ViewBuilder let top: Top

    @Environment(AppModel.self) private var app
    @FocusState private var namingFocused: Bool

    private var record: PageRecord { app.notes.record(for: key) }

    private var parts: [NotebookPart] {
        let all = app.notes.parts(for: key)
        guard let matching else { return all }
        return all.compactMap { part in
            let found = part.notes.filter { matching.contains($0.id) }
            return found.isEmpty ? nil : NotebookPart(kind: part.kind, title: part.title, notes: found)
        }
    }

    var body: some View {
        let parts = self.parts
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                if !parts.isEmpty { bar(parts, reader: reader) }
                ScrollView {
                    // Not lazy: jumping needs every section laid out, and a page has dozens of notes at most.
                    VStack(alignment: .leading, spacing: 12) {
                        top
                        undo
                        ForEach(parts) { part in
                            section(part, reader: reader)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .animation(.snappy, value: parts)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .onChange(of: app.focusedNoteID) { _, id in
                guard let id, let part = parts.first(where: { $0.notes.contains { $0.id == id } }) else { return }
                app.notes.setCollapsed([part.id], false, for: key)
                go(to: id, reader)
            }
            .onChange(of: app.notebookTarget, initial: true) { _, target in
                guard let target, app.notes.parts(for: key).contains(where: { $0.id == target }) else { return }
                app.notebookTarget = nil
                jump(to: target, reader)
            }
        }
    }

    // MARK: Moving around

    private func jump(to id: String, _ reader: ScrollViewProxy) {
        withAnimation(.snappy) { app.notes.setCollapsed([id], false, for: key) }
        go(to: anchor(id), reader)
    }

    /// The buttons in the row above already go by the plain id.
    private func anchor(_ id: String) -> String { "section-" + id }

    /// Waits a moment, since a section that was shut has to lay out first.
    private func go<ID: Hashable & Sendable>(to id: ID, _ reader: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            withAnimation(.snappy) { reader.scrollTo(id, anchor: .top) }
        }
    }

    private func bar(_ parts: [NotebookPart], reader: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(parts) { part in
                        Button { jump(to: part.id, reader) } label: {
                            HStack(spacing: 5) {
                                Text(part.title)
                                Text(verbatim: "\(part.notes.count)").foregroundStyle(.secondary).monospacedDigit()
                            }
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 11)
                            .frame(height: 32)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Go to \(part.title), \(part.notes.count)")
                        .accessibilityIdentifier("jump-\(part.id)")
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
            }
            .clipped()
            arrange(parts)
        }
        .overlay(alignment: .bottom) { Divider() }
    }

    private func arrange(_ parts: [NotebookPart]) -> some View {
        Menu("Arrange", systemImage: "list.bullet.indent") {
            Button("New section", systemImage: "plus.rectangle.on.rectangle") { addSection() }
            Picker("Sort by", systemImage: "arrow.up.arrow.down",
                   selection: Binding(get: { record.sort }, set: { app.notes.setSort($0, for: key) })) {
                Text("Order on the page").tag(NoteSort.automatic)
                Text("Newest first").tag(NoteSort.newest)
                Text("Oldest first").tag(NoteSort.oldest)
                Text("Color").tag(NoteSort.color)
            }
            .pickerStyle(.menu)
            Section {
                Button("Close all sections", systemImage: "rectangle.compress.vertical") { collapse(parts, true) }
                Button("Open all sections", systemImage: "rectangle.expand.vertical") { collapse(parts, false) }
            }
            Section {
                FolderMenu(key: key)
                Button(record.isPinned ? "Unpin page" : "Pin page", systemImage: record.isPinned ? "pin.slash" : "pin") {
                    app.notes.setPinned(page: key, !record.isPinned)
                }
                ShareLink("Share notes", item: app.notes.markdown(for: app.notes.notes(for: key)))
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .frame(width: 48, height: 44)
        .contentShape(Rectangle())
        .padding(.trailing, 6)
        .accessibilityIdentifier("arrange")
    }

    private func collapse(_ parts: [NotebookPart], _ shut: Bool) {
        withAnimation(.snappy) { app.notes.setCollapsed(parts.map(\.id), shut, for: key) }
    }

    // MARK: Sections

    @ViewBuilder private func section(_ part: NotebookPart, reader: ScrollViewProxy) -> some View {
        let shut = matching == nil && record.collapsed.contains(part.id)
        header(part, shut: shut)
            .id(anchor(part.id))
            .dropDestination(for: String.self) { items, _ in drop(items, in: part) }
        if !shut {
            if part.notes.isEmpty {
                Text("Drag notes here, or add one from the menu.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { items, _ in drop(items, in: part) }
            }
            ForEach(Array(part.notes.enumerated()), id: \.element.id) { index, note in
                if let heading = heading(above: index, in: part) {
                    Text(heading).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.top, index == 0 ? 0 : 6)
                }
                NoteCard(note: note, tab: tab).id(note.id)
            }
        }
    }

    /// The page's own heading, where the highlights under it begin.
    private func heading(above index: Int, in part: NotebookPart) -> String? {
        guard part.kind == .highlights, record.sort == .automatic, !part.notes.contains(where: { $0.order != nil }),
              let heading = part.notes[index].heading, heading != title else { return nil }
        return index > 0 && part.notes[index - 1].heading == heading ? nil : heading
    }

    @ViewBuilder private func header(_ part: NotebookPart, shut: Bool) -> some View {
        if let id = part.sectionID, app.namingSection == id {
            nameField
        } else {
            titled(part, shut: shut)
        }
    }

    private var nameField: some View {
        @Bindable var app = app
        return TextField("Section name", text: $app.sectionName)
            .font(.headline)
            .focused($namingFocused)
            .submitLabel(.done)
            .onSubmit(saveName)
            .onChange(of: namingFocused) { _, focused in if !focused { saveName() } }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .task {
                // The menu has to finish closing before the keyboard will come.
                try? await Task.sleep(nanoseconds: 350_000_000)
                namingFocused = true
            }
            .accessibilityIdentifier("sectionName")
    }

    private func titled(_ part: NotebookPart, shut: Bool) -> some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(.snappy) { app.notes.setCollapsed([part.id], !shut, for: key) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(shut ? -90 : 0))
                    Text(part.title).font(.headline)
                    Text(verbatim: "\(part.notes.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(part.title)
            .accessibilityValue(shut ? "Closed, \(part.notes.count)" : "Open, \(part.notes.count)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("part-\(part.id)")
            if let id = part.sectionID { sectionMenu(part, id: id) }
        }
    }

    private func sectionMenu(_ part: NotebookPart, id: UUID) -> some View {
        Menu("Section actions", systemImage: "ellipsis") {
            Button("Add a note here", systemImage: "square.and.pencil") {
                app.writeNote(url: url, title: title, section: id, isPrivate: tab?.isPrivate ?? false)
            }
            Button("Rename", systemImage: "pencil") { startNaming(id, part.title) }
            if record.sections.first?.id != id {
                Button("Move up", systemImage: "arrow.up") { withAnimation(.snappy) { app.notes.moveSection(id, by: -1, on: key) } }
            }
            if record.sections.last?.id != id {
                Button("Move down", systemImage: "arrow.down") { withAnimation(.snappy) { app.notes.moveSection(id, by: 1, on: key) } }
            }
            Button("Remove section, keep notes", systemImage: "trash", role: .destructive) {
                withAnimation(.snappy) { app.notes.deleteSection(id, on: key) }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }

    /// Only sections someone made take notes from elsewhere. Dropping on another sends a note back where it belongs.
    private func drop(_ items: [String], in part: NotebookPart) -> Bool {
        guard let id = items.first.flatMap({ UUID(uuidString: $0) }), app.notes.note(id)?.pageKey == key else { return false }
        withAnimation(.snappy) { app.notes.move(id, toSection: part.sectionID) }
        return true
    }

    @ViewBuilder private var undo: some View {
        if let note = app.deletedNote, note.pageKey == key {
            HStack {
                Text("Note deleted")
                Spacer()
                Button("Undo") { withAnimation(.snappy) { app.undoDelete() } }.buttonStyle(.borderless)
            }
            .font(.subheadline)
        }
    }

    private func addSection() {
        var id: UUID?
        withAnimation(.snappy) { id = app.notes.addSection("New section", to: key) }
        guard let id else { return }
        startNaming(id, "")
        app.notebookTarget = id.uuidString
    }

    private func startNaming(_ id: UUID, _ current: String) {
        app.sectionName = current
        app.namingSection = id
    }

    /// An empty name leaves the one it has.
    private func saveName() {
        guard let id = app.namingSection else { return }
        app.namingSection = nil
        app.notes.renameSection(id, app.sectionName, on: key)
    }
}

/// Puts a page in a folder.
struct FolderMenu: View {
    let key: PageKey
    @Environment(AppModel.self) private var app

    var body: some View {
        if !app.notes.folders.isEmpty {
            Picker("Folder", systemImage: "folder", selection: Binding(get: { app.notes.record(for: key).folderID },
                                                                       set: { app.notes.setFolder($0, for: key) })) {
                Text("None").tag(UUID?.none)
                ForEach(app.notes.folders) { Text(app.notes.folderTitle($0)).tag(UUID?.some($0.id)) }
            }
            .pickerStyle(.menu)
        }
    }
}
