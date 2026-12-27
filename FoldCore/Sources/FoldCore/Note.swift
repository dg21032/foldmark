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

    public init(id: UUID = UUID(), pageKey: PageKey, pageURL: URL, pageTitle: String, text: String,
                anchor: TextAnchor?, color: HighlightColor, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.pageKey = pageKey
        self.pageURL = pageURL
        self.pageTitle = pageTitle
        self.text = text
        self.anchor = anchor
        self.color = color
        self.createdAt = createdAt
        self.updatedAt = updatedAt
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
