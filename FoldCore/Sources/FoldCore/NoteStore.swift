import Foundation
import Observation

@MainActor
@Observable
public final class NoteStore {
    /// Newest first.
    public private(set) var notes: [Note] = []
    public private(set) var saveError: String?
    /// Set when loading the saved file went wrong.
    public private(set) var loadNotice: String?

    private var organizer = Organizer()

    private let file: JSONFile
    private let blocked: String?
    private let organizerFile: JSONFile
    private let organizerBlocked: String?

    /// Pass nil to keep notes in memory only.
    public init(fileURL: URL?) {
        let file = JSONFile(url: fileURL)
        let loaded: LoadResult<LossyList<Note>> = file.load(LossyList<Note>.self)
        self.file = file
        self.blocked = loaded.blocked
        self.notes = (loaded.value?.items ?? []).sorted { $0.createdAt > $1.createdAt }
        let beside: URL? = fileURL.map {
            $0.deletingPathExtension().appendingPathExtension("organizer").appendingPathExtension("json")
        }
        let organizerFile = JSONFile(url: beside)
        let arranged: LoadResult<Organizer> = organizerFile.load(Organizer.self)
        self.organizerFile = organizerFile
        self.organizerBlocked = arranged.blocked
        self.organizer = arranged.value ?? Organizer()
        self.saveError = loaded.blocked ?? arranged.blocked
        self.loadNotice = loaded.notice ?? arranged.notice
    }

    public func notes(for key: PageKey) -> [Note] {
        return notes.filter { $0.pageKey == key }
    }

    /// Returns nil when the URL has no page key.
    @discardableResult
    public func add(text: String, url: URL, title: String, anchor: TextAnchor?, color: HighlightColor,
                    kind: NoteKind = .note, heading: String = "", section: UUID? = nil) -> Note? {
        guard let key = PageKey(url) else {
            return nil
        }
        let now: Date = StoreDate.now()
        let note = Note(pageKey: key, pageURL: url, pageTitle: title, text: text,
                        anchor: anchor, color: color, createdAt: now, updatedAt: now,
                        kind: kind, title: heading, sectionID: section)
        notes.insert(note, at: 0)
        persist()
        return note
    }

    public func update(_ id: UUID, text: String, color: HighlightColor) {
        change(id) {
            $0.text = text
            $0.color = color
        }
    }

    /// `edits` is false for arranging, which doesn't make a note newer.
    private func change(_ id: UUID, edits: Bool = true, _ body: (inout Note) -> Void) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            return
        }
        var note: Note = notes[index]
        body(&note)
        if note == notes[index] {
            return
        }
        if edits {
            note.updatedAt = StoreDate.now()
        }
        notes[index] = note
        persist()
    }

    public func note(_ id: UUID) -> Note? {
        return notes.first { $0.id == id }
    }

    public func setPinned(_ id: UUID, _ pinned: Bool) {
        change(id, edits: false) { $0.isPinned = pinned }
    }

    public func setColor(_ id: UUID, _ color: HighlightColor) {
        change(id, edits: false) { $0.color = color }
    }

    public func toggleTask(_ id: UUID, line: Int) {
        change(id) { $0.text = NoteMarkdown.togglingTask(in: $0.text, line: line) }
    }

    public func addComment(_ text: String, to id: UUID) {
        let trimmed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return
        }
        change(id) { $0.comments.append(NoteComment(text: trimmed, createdAt: StoreDate.now())) }
    }

    public func deleteComment(_ comment: UUID, from id: UUID) {
        change(id) { note in note.comments.removeAll { $0.id == comment } }
    }

    /// Keeps an AI result under its page. A newer result of the same kind and title takes the old one's place,
    /// comments and all, unless someone has edited it.
    @discardableResult
    public func keep(_ kind: NoteKind, heading: String, text: String, url: URL, title: String) -> Note? {
        guard let key = PageKey(url) else {
            return nil
        }
        let now: Date = StoreDate.now()
        var note = Note(pageKey: key, pageURL: url, pageTitle: title, text: text, anchor: nil, color: .yellow,
                        createdAt: now, updatedAt: now, kind: kind, title: heading)
        let before: Int? = notes.firstIndex { (old: Note) -> Bool in
            guard old.pageKey == key, old.kind == kind, old.title == heading else {
                return false
            }
            let lastComment: Date = old.comments.last?.createdAt ?? old.createdAt
            return old.updatedAt <= max(old.createdAt, lastComment)
        }
        if let before = before {
            let old: Note = notes.remove(at: before)
            note.comments = old.comments
            note.sectionID = old.sectionID
            note.isPinned = old.isPinned
            note.order = old.order
        }
        notes.insert(note, at: 0)
        persist()
        return note
    }

    /// Where highlights are on their page, top to bottom, with the heading above each.
    public func setPlaces(_ places: [(id: UUID, heading: String?)]) {
        var changed: Bool = false
        for (position, place) in places.enumerated() {
            guard let index = notes.firstIndex(where: { $0.id == place.id }),
                  notes[index].place != position || notes[index].heading != place.heading else {
                continue
            }
            notes[index].place = position
            notes[index].heading = place.heading
            changed = true
        }
        if changed {
            persist()
        }
    }

    public func delete(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            return
        }
        notes.remove(at: index)
        persist()
    }

    /// Puts a deleted note back in its place.
    public func restore(_ note: Note) {
        if notes.contains(where: { $0.id == note.id }) {
            return
        }
        let index: Int = notes.firstIndex(where: { $0.createdAt <= note.createdAt }) ?? notes.count
        notes.insert(note, at: index)
        persist()
    }

    /// Case and diacritic insensitive. Every word must match. An empty query returns everything.
    public func search(_ query: String) -> [Note] {
        let words: [String] = NoteStore.fold(query).split(whereSeparator: { $0.isWhitespace }).map { String($0) }
        if words.isEmpty {
            return notes
        }
        return notes.filter { (note: Note) -> Bool in
            let record: PageRecord = record(for: note.pageKey)
            let folder: String = record.folderID.flatMap { id in folders.first { $0.id == id }?.name } ?? ""
            let section: String = note.sectionID.flatMap { id in record.sections.first { $0.id == id }?.title } ?? ""
            let fields: [String] = [note.text, note.anchor?.exact ?? "", note.pageTitle, note.pageURL.host ?? "",
                                    note.title, note.heading ?? "", folder, section,
                                    (record.groupPath ?? record.topics?.path ?? []).joined(separator: " ")] + note.comments.map { $0.text }
            let haystack: String = NoteStore.fold(fields.joined(separator: "\n"))
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    public var pages: [NotedPage] {
        let groups: [PageKey: [Note]] = Dictionary(grouping: notes, by: { $0.pageKey })
        var result: [NotedPage] = []
        for (key, items) in groups {
            guard let latest = items.max(by: { $0.updatedAt < $1.updatedAt }) else {
                continue
            }
            result.append(NotedPage(key: key, url: latest.pageURL, title: latest.pageTitle,
                                    notes: items, updatedAt: latest.updatedAt))
        }
        return result.sorted { (a: NotedPage, b: NotedPage) -> Bool in
            if a.updatedAt != b.updatedAt {
                return a.updatedAt > b.updatedAt
            }
            return a.id < b.id
        }
    }

    // MARK: Arranging

    public var folders: [NoteFolder] { organizer.folders }

    public func record(for key: PageKey) -> PageRecord {
        return organizer.pages[key.value] ?? PageRecord()
    }

    public func parts(for key: PageKey) -> [NotebookPart] {
        return NotebookPart.parts(of: notes(for: key), record: record(for: key))
    }

    private func arrange(_ key: PageKey, _ body: (inout PageRecord) -> Void) {
        var changed: PageRecord = record(for: key)
        body(&changed)
        if changed == record(for: key) {
            return
        }
        organizer.pages[key.value] = changed == PageRecord() ? nil : changed
        persistOrganizer()
    }

    public func setPinned(page key: PageKey, _ pinned: Bool) {
        arrange(key) { $0.isPinned = pinned }
    }

    /// Choosing an order also drops any arrangement made by hand.
    public func setSort(_ sort: NoteSort, for key: PageKey) {
        arrange(key) { $0.sort = sort }
        for index in notes.indices where notes[index].pageKey == key {
            notes[index].order = nil
        }
        persist()
    }

    public func setCollapsed(_ ids: [String], _ collapsed: Bool, for key: PageKey) {
        arrange(key) { record in
            if collapsed {
                record.collapsed.formUnion(ids)
            } else {
                record.collapsed.subtract(ids)
            }
        }
    }

    @discardableResult
    public func addSection(_ title: String, to key: PageKey) -> UUID? {
        let name: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return nil
        }
        let section = NoteSection(title: name)
        arrange(key) { $0.sections.append(section) }
        return section.id
    }

    public func renameSection(_ id: UUID, _ title: String, on key: PageKey) {
        let name: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        arrange(key) { record in
            if !name.isEmpty, let index = record.sections.firstIndex(where: { $0.id == id }) {
                record.sections[index].title = name
            }
        }
    }

    public func moveSection(_ id: UUID, by offset: Int, on key: PageKey) {
        arrange(key) { record in
            guard let index = record.sections.firstIndex(where: { $0.id == id }),
                  record.sections.indices.contains(index + offset) else {
                return
            }
            record.sections.swapAt(index, index + offset)
        }
    }

    /// The notes in it stay, and go back to where their kind belongs.
    public func deleteSection(_ id: UUID, on key: PageKey) {
        for index in notes.indices where notes[index].pageKey == key && notes[index].sectionID == id {
            notes[index].sectionID = nil
            notes[index].order = nil
        }
        persist()
        arrange(key) { record in
            record.sections.removeAll { $0.id == id }
            record.collapsed.remove(id.uuidString)
        }
    }

    /// Puts a note in a section, or with nil back where its kind belongs.
    public func move(_ id: UUID, toSection section: UUID?) {
        change(id, edits: false) {
            if $0.sectionID != section {
                $0.sectionID = section
                $0.order = nil
            }
        }
    }

    /// Drops a note in front of another, in that one's section.
    public func move(_ id: UUID, before target: UUID) {
        guard id != target, let moving = note(id), let goal = note(target), moving.pageKey == goal.pageKey,
              let part = parts(for: goal.pageKey).first(where: { $0.notes.contains { $0.id == target } }) else {
            return
        }
        // A part that isn't someone's own section only takes the notes that belong there.
        if part.sectionID == nil && NotebookPart.automaticKind(for: moving) != part.kind {
            return
        }
        var ids: [UUID] = part.notes.map { $0.id }.filter { $0 != id }
        ids.insert(id, at: ids.firstIndex(of: target) ?? ids.count)
        for (position, other) in ids.enumerated() {
            guard let index = notes.firstIndex(where: { $0.id == other }) else {
                continue
            }
            notes[index].order = position
            if other == id {
                notes[index].sectionID = part.sectionID
                notes[index].isPinned = goal.isPinned
            }
        }
        persist()
    }

    @discardableResult
    public func addFolder(_ name: String, in parent: UUID? = nil) -> UUID? {
        let trimmed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        let folder = NoteFolder(name: trimmed, parentID: parent)
        organizer.folders.append(folder)
        persistOrganizer()
        return folder.id
    }

    public func renameFolder(_ id: UUID, _ name: String) {
        let trimmed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = organizer.folders.firstIndex(where: { $0.id == id }) else {
            return
        }
        organizer.folders[index].name = trimmed
        persistOrganizer()
    }

    /// The pages and folders in it stay, one level up.
    public func deleteFolder(_ id: UUID) {
        let parent: UUID? = folders.first { $0.id == id }?.parentID
        organizer.folders.removeAll { $0.id == id }
        for index in organizer.folders.indices where organizer.folders[index].parentID == id {
            organizer.folders[index].parentID = parent
        }
        for (key, record) in organizer.pages where record.folderID == id {
            organizer.pages[key]?.folderID = parent
        }
        persistOrganizer()
    }

    /// Does nothing when that would put a folder inside itself.
    public func moveFolder(_ id: UUID, into parent: UUID?) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else {
            return
        }
        var above: UUID? = parent
        while let current = above {
            if current == id {
                return
            }
            above = folders.first { $0.id == current }?.parentID
        }
        organizer.folders[index].parentID = parent
        persistOrganizer()
    }

    /// "Science / Birds", for menus.
    public func folderTitle(_ folder: NoteFolder) -> String {
        var names: [String] = [folder.name]
        var above: UUID? = folder.parentID
        while let id = above, names.count < 20, let parent = folders.first(where: { $0.id == id }) {
            names.insert(parent.name, at: 0)
            above = parent.parentID
        }
        return names.joined(separator: " / ")
    }

    // MARK: Groups

    public func setTopics(_ topics: PageTopics, for key: PageKey) {
        if !topics.path.isEmpty || !topics.labels.isEmpty {
            arrange(key) { $0.topics = topics }
        }
    }

    /// Puts a page in a group of its site. Nil goes back to where its topics say.
    public func setGroup(_ path: [String]?, for key: PageKey) {
        arrange(key) { $0.groupPath = path }
    }

    /// The new name holds for pages that join the topic later too.
    public func renameGroup(_ group: NoteGroup, to title: String) {
        let name: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let site = group.site, let old = group.path.last else {
            return
        }
        let key: String = TopicNames(renamed: organizer.topicNames[site] ?? [:]).key(old)
        organizer.topicNames[site, default: [:]][key] = name
        persistOrganizer()
    }

    /// Pages by site, then by topic within it. Sites with a single page come back separately.
    public func siteGroups(of pages: [NotedPage]) -> (groups: [NoteGroup], loose: [NotedPage]) {
        return NoteGroup.sites(of: pages, names: organizer.topicNames) { self.record(for: $0) }
    }

    /// Pages by folder. Pages in no folder come back separately.
    public func folderGroups(of pages: [NotedPage], includingEmpty: Bool) -> (groups: [NoteGroup], loose: [NotedPage]) {
        let known: Set<UUID> = Set(folders.map { $0.id })
        var inside: [UUID: [NotedPage]] = [:]
        var loose: [NotedPage] = []
        for page in pages {
            if let id = record(for: page.key).folderID, known.contains(id) {
                inside[id, default: []].append(page)
            } else {
                loose.append(page)
            }
        }
        func build(_ parent: UUID?, _ path: [String]) -> [NoteGroup] {
            guard path.count < 20 else {
                return []
            }
            return folders.filter { $0.parentID == parent }.compactMap { (folder: NoteFolder) -> NoteGroup? in
                let below: [String] = path + [folder.name]
                let group = NoteGroup(id: folder.id.uuidString, title: folder.name, path: below, site: nil, folderID: folder.id,
                                      groups: build(folder.id, below), pages: inside[folder.id] ?? [])
                return includingEmpty || group.count > 0 ? group : nil
            }
        }
        return (build(nil, []), loose)
    }

    public func setFolder(_ folder: UUID?, for key: PageKey) {
        arrange(key) { $0.folderID = folder }
    }

    /// Every tag with the number of notes that have it, most used first.
    public var tags: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for tag in notes.flatMap({ $0.tags }) {
            counts[tag, default: 0] += 1
        }
        return counts.map { (name: $0.key, count: $0.value) }.sorted {
            $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count
        }
    }

    /// Markdown grouped by page, in the order the pages first appear.
    public func markdown(for notes: [Note]) -> String {
        var order: [PageKey] = []
        var groups: [PageKey: [Note]] = [:]
        for note in notes {
            if groups[note.pageKey] == nil {
                order.append(note.pageKey)
            }
            groups[note.pageKey, default: []].append(note)
        }
        var sections: [String] = []
        for key in order {
            guard let items = groups[key], let first = items.first else {
                continue
            }
            var blocks: [String] = []
            let title: String = first.pageTitle.isEmpty ? (first.pageURL.host ?? key.value) : first.pageTitle
            let link: String = first.pageURL.absoluteString
                .replacingOccurrences(of: "(", with: "%28")
                .replacingOccurrences(of: ")", with: "%29")
            blocks.append("## [" + NoteStore.escapeTitle(title) + "](" + link + ")")
            let parts: [NotebookPart] = NotebookPart.parts(of: items, record: record(for: key)).filter { !$0.notes.isEmpty }
            for part in parts {
                if parts.count > 1 {
                    blocks.append("### " + NoteStore.escapeTitle(part.title))
                }
                for note in part.notes {
                    blocks += NoteStore.markdownBlocks(of: note)
                }
            }
            sections.append(blocks.joined(separator: "\n\n"))
        }
        return sections.isEmpty ? "" : sections.joined(separator: "\n\n") + "\n"
    }

    private static func markdownBlocks(of note: Note) -> [String] {
        var blocks: [String] = []
        if !note.title.isEmpty {
            blocks.append("**" + escapeTitle(note.title) + "**")
        }
        if let anchor = note.anchor, !anchor.exact.isEmpty {
            let lines = anchor.exact.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
            blocks.append(lines.map { "> " + String($0) }.joined(separator: "\n"))
        }
        if !note.text.isEmpty {
            blocks.append(note.text)
        }
        if !note.comments.isEmpty {
            blocks.append(note.comments.map { "- Comment: " + $0.text.replacingOccurrences(of: "\n", with: "\n  ") }
                .joined(separator: "\n"))
        }
        return blocks
    }

    private static func fold(_ text: String) -> String {
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func escapeTitle(_ title: String) -> String {
        var result: String = ""
        for character in title {
            if character.isNewline {
                result += " "
            } else if character == "[" || character == "]" || character == "\\" {
                result += "\\"
                result.append(character)
            } else {
                result.append(character)
            }
        }
        return result
    }

    private func persist() {
        if let blocked = blocked {
            saveError = blocked
            return
        }
        saveError = file.save(notes)
    }

    private func persistOrganizer() {
        if let organizerBlocked = organizerBlocked {
            saveError = organizerBlocked
            return
        }
        saveError = blocked ?? organizerFile.save(organizer)
    }
}
