import Foundation

public enum HighlightColor: String, Codable, CaseIterable, Sendable {
    case yellow, green, blue, pink
}

/// A text quote anchor, as produced by the page script.
public struct TextAnchor: Codable, Hashable, Sendable {
    public var exact: String
    public var prefix: String
    public var suffix: String

    public init(exact: String, prefix: String, suffix: String) {
        self.exact = exact
        self.prefix = prefix
        self.suffix = suffix
    }
}

/// Where a note came from.
public enum NoteKind: String, Codable, CaseIterable, Sendable {
    case note, summary, answer, bias
}

/// A remark on a note.
public struct NoteComment: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var text: String
    public let createdAt: Date

    public init(id: UUID = UUID(), text: String, createdAt: Date) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

public struct Note: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let pageKey: PageKey
    public var pageURL: URL
    public var pageTitle: String
    public var text: String
    public var anchor: TextAnchor?
    public var color: HighlightColor
    public let createdAt: Date
    public var updatedAt: Date
    public var kind: NoteKind
    /// The question an answer is for, or the kind of summary.
    public var title: String
    /// A section the person made. Nil puts the note where its kind belongs.
    public var sectionID: UUID?
    /// Set once notes in a section have been arranged by hand.
    public var order: Int?
    public var isPinned: Bool
    public var comments: [NoteComment]
    /// The heading a highlight sits under on the page, and how far down the page it is.
    public var heading: String?
    public var place: Int?

    public init(id: UUID = UUID(), pageKey: PageKey, pageURL: URL, pageTitle: String, text: String,
                anchor: TextAnchor?, color: HighlightColor, createdAt: Date, updatedAt: Date,
                kind: NoteKind = .note, title: String = "", sectionID: UUID? = nil) {
        self.id = id
        self.pageKey = pageKey
        self.pageURL = pageURL
        self.pageTitle = pageTitle
        self.text = text
        self.anchor = anchor
        self.color = color
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.kind = kind
        self.title = title
        self.sectionID = sectionID
        self.order = nil
        self.isPinned = false
        self.comments = []
        self.heading = nil
        self.place = nil
    }

    /// Everything after `updatedAt` is missing from notes saved by older versions.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        pageKey = try values.decode(PageKey.self, forKey: .pageKey)
        pageURL = try values.decode(URL.self, forKey: .pageURL)
        pageTitle = try values.decode(String.self, forKey: .pageTitle)
        text = try values.decode(String.self, forKey: .text)
        anchor = try values.decodeIfPresent(TextAnchor.self, forKey: .anchor)
        color = try values.decode(HighlightColor.self, forKey: .color)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        let rawKind: String? = try values.decodeIfPresent(String.self, forKey: .kind)
        kind = rawKind.flatMap { NoteKind(rawValue: $0) } ?? .note
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        sectionID = try values.decodeIfPresent(UUID.self, forKey: .sectionID)
        order = try values.decodeIfPresent(Int.self, forKey: .order)
        isPinned = try values.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        comments = try values.decodeIfPresent([NoteComment].self, forKey: .comments) ?? []
        heading = try values.decodeIfPresent(String.self, forKey: .heading)
        place = try values.decodeIfPresent(Int.self, forKey: .place)
    }

    /// Words written as #tag, in the note and its comments. Lowercase, in order, each once.
    /// AI text has none of its own.
    public var tags: [String] {
        var result: [String] = []
        let sources: [String] = (kind == .note ? [text] : []) + comments.map { $0.text }
        for tag in sources.flatMap({ NoteMarkdown.tags(in: $0) }) where !result.contains(tag) {
            result.append(tag)
        }
        return result
    }

    public var openTasks: Int {
        return NoteMarkdown.blocks(in: text).filter { $0.kind == .task(done: false) }.count
    }
}

/// All the notes of one page.
public struct NotedPage: Identifiable, Hashable, Sendable {
    public var id: String
    public let key: PageKey
    public let url: URL
    public let title: String
    public let notes: [Note]
    public let updatedAt: Date

    public init(key: PageKey, url: URL, title: String, notes: [Note], updatedAt: Date) {
        self.id = key.value
        self.key = key
        self.url = url
        self.title = title
        self.notes = notes
        self.updatedAt = updatedAt
    }
}
