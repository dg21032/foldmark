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

    private let file: JSONFile
    private let blocked: String?

    /// Pass nil to keep notes in memory only.
    public init(fileURL: URL?) {
        let file = JSONFile(url: fileURL)
        let loaded: LoadResult<LossyList<Note>> = file.load(LossyList<Note>.self)
        self.file = file
        self.blocked = loaded.blocked
        self.notes = (loaded.value?.items ?? []).sorted { $0.createdAt > $1.createdAt }
        self.saveError = loaded.blocked
        self.loadNotice = loaded.notice
    }

    public func notes(for key: PageKey) -> [Note] {
        return notes.filter { $0.pageKey == key }
    }

    /// Returns nil when the URL has no page key.
    @discardableResult
    public func add(text: String, url: URL, title: String, anchor: TextAnchor?, color: HighlightColor) -> Note? {
        guard let key = PageKey(url) else {
            return nil
        }
        let now: Date = StoreDate.now()
        let note = Note(pageKey: key, pageURL: url, pageTitle: title, text: text,
                        anchor: anchor, color: color, createdAt: now, updatedAt: now)
        notes.insert(note, at: 0)
        persist()
        return note
    }

    public func update(_ id: UUID, text: String, color: HighlightColor) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            return
        }
        var note: Note = notes[index]
        note.text = text
        note.color = color
        note.updatedAt = StoreDate.now()
        notes[index] = note
        persist()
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
            let fields: [String] = [note.text, note.anchor?.exact ?? "", note.pageTitle, note.pageURL.host ?? ""]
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
            for note in items {
                if let anchor = note.anchor, !anchor.exact.isEmpty {
                    let lines = anchor.exact.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
                    blocks.append(lines.map { "> " + String($0) }.joined(separator: "\n"))
                }
                if !note.text.isEmpty {
                    blocks.append(note.text)
                }
            }
            sections.append(blocks.joined(separator: "\n\n"))
        }
        return sections.isEmpty ? "" : sections.joined(separator: "\n\n") + "\n"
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
}
