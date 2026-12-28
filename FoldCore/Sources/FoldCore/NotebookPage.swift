import Foundation

/// A section someone made on a page of the notebook.
public struct NoteSection: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var title: String

    public init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
    }
}

/// Pages kept together. Folders can sit inside each other.
public struct NoteFolder: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var parentID: UUID?

    public init(id: UUID = UUID(), name: String, parentID: UUID? = nil) {
        self.id = id
        self.name = name
        self.parentID = parentID
    }
}

public enum NoteSort: String, Codable, CaseIterable, Sendable {
    /// Highlights as they come on the page, everything else newest first.
    case automatic
    case newest, oldest, color
}

/// Where a page says it belongs, as the page script found it.
public struct PageTopics: Codable, Hashable, Sendable {
    /// Broad to specific: a classification or breadcrumbs.
    public var path: [String]
    /// Categories, in no order.
    public var labels: [String]

    public init(path: [String], labels: [String]) {
        self.path = path
        self.labels = labels
    }
}

/// How one page of the notebook is arranged.
public struct PageRecord: Codable, Hashable, Sendable {
    public var folderID: UUID?
    public var isPinned: Bool = false
    public var sections: [NoteSection] = []
    /// Keys of the sections that are folded shut.
    public var collapsed: Set<String> = []
    public var sort: NoteSort = .automatic
    public var topics: PageTopics?
    /// Where someone put the page inside its site. Empty is the top; nil leaves it to the page's topics.
    public var groupPath: [String]?

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        folderID = try values.decodeIfPresent(UUID.self, forKey: .folderID)
        isPinned = try values.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        sections = try values.decodeIfPresent([NoteSection].self, forKey: .sections) ?? []
        collapsed = try values.decodeIfPresent(Set<String>.self, forKey: .collapsed) ?? []
        let rawSort: String? = try values.decodeIfPresent(String.self, forKey: .sort)
        sort = rawSort.flatMap { NoteSort(rawValue: $0) } ?? .automatic
        topics = try values.decodeIfPresent(PageTopics.self, forKey: .topics)
        groupPath = try values.decodeIfPresent([String].self, forKey: .groupPath)
    }
}

/// Folders and page arrangements, saved beside the notes.
struct Organizer: Codable, Sendable {
    var folders: [NoteFolder] = []
    /// By `PageKey.value`.
    var pages: [String: PageRecord] = [:]
    /// Topics people renamed, by site and then by the topic's key.
    var topicNames: [String: [String: String]] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        folders = try values.decodeIfPresent([NoteFolder].self, forKey: .folders) ?? []
        pages = try values.decodeIfPresent([String: PageRecord].self, forKey: .pages) ?? [:]
        topicNames = try values.decodeIfPresent([String: [String: String]].self, forKey: .topicNames) ?? [:]
    }
}

/// One part of a page as it is shown.
public struct NotebookPart: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case summary, custom(UUID), notes, highlights, questions, bias
    }

    public let kind: Kind
    public let title: String
    public let notes: [Note]

    public init(kind: Kind, title: String, notes: [Note]) {
        self.kind = kind
        self.title = title
        self.notes = notes
    }

    /// Stable, and what `PageRecord.collapsed` holds.
    public var id: String {
        switch kind {
        case .summary: return "summary"
        case .custom(let id): return id.uuidString
        case .notes: return "notes"
        case .highlights: return "highlights"
        case .questions: return "questions"
        case .bias: return "bias"
        }
    }

    public var sectionID: UUID? {
        if case .custom(let id) = kind {
            return id
        }
        return nil
    }

    static func automaticKind(for note: Note) -> Kind {
        switch note.kind {
        case .summary: return .summary
        case .answer: return .questions
        case .bias: return .bias
        case .note: return note.anchor == nil ? .notes : .highlights
        }
    }

    /// The parts of a page. Sections someone made are there even when empty; the others only when needed.
    public static func parts(of notes: [Note], record: PageRecord) -> [NotebookPart] {
        let known: Set<UUID> = Set(record.sections.map { $0.id })
        var groups: [Kind: [Note]] = [:]
        for note in notes {
            if let id = note.sectionID, known.contains(id) {
                groups[.custom(id), default: []].append(note)
            } else {
                groups[automaticKind(for: note), default: []].append(note)
            }
        }
        var wanted: [(Kind, String)] = [(.summary, "Summary")]
        wanted += record.sections.map { (Kind.custom($0.id), $0.title) }
        wanted += [(.notes, "Notes"), (.highlights, "Highlights"), (.questions, "Questions"), (.bias, "Bias check")]
        return wanted.compactMap { (kind: Kind, title: String) -> NotebookPart? in
            let found: [Note] = groups[kind] ?? []
            if case .custom = kind {
                return NotebookPart(kind: kind, title: title, notes: sorted(found, by: record.sort))
            }
            return found.isEmpty ? nil : NotebookPart(kind: kind, title: title, notes: sorted(found, by: record.sort))
        }
    }

    /// Pinned first. Notes arranged by hand keep that order, with newer ones above them.
    static func sorted(_ notes: [Note], by sort: NoteSort) -> [Note] {
        let arranged: Bool = notes.contains { $0.order != nil }
        return notes.sorted { (a: Note, b: Note) -> Bool in
            if a.isPinned != b.isPinned {
                return a.isPinned
            }
            if arranged && a.order != b.order {
                return (a.order ?? -1) < (b.order ?? -1)
            }
            switch sort {
            case .automatic:
                if let first = a.place, let second = b.place, first != second {
                    return first < second
                }
                if (a.anchor == nil) != (b.anchor == nil) {
                    return a.anchor == nil
                }
            case .newest:
                break
            case .oldest:
                if a.createdAt != b.createdAt {
                    return a.createdAt < b.createdAt
                }
            case .color:
                let all: [HighlightColor] = HighlightColor.allCases
                if a.color != b.color {
                    return (all.firstIndex(of: a.color) ?? 0) < (all.firstIndex(of: b.color) ?? 0)
                }
            }
            if a.createdAt != b.createdAt {
                return a.createdAt > b.createdAt
            }
            return a.id.uuidString < b.id.uuidString
        }
    }
}
