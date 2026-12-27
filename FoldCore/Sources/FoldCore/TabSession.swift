import Foundation

public struct SavedTab: Codable, Hashable, Sendable {
    public let id: UUID
    public var url: URL
    public var title: String

    public init(id: UUID, url: URL, title: String) {
        self.id = id
        self.url = url
        self.title = title
    }
}

public struct TabSession: Codable, Sendable {
    public var tabs: [SavedTab]
    public var selected: UUID?

    public init(tabs: [SavedTab], selected: UUID?) {
        self.tabs = tabs
        self.selected = selected
    }

    private enum CodingKeys: String, CodingKey {
        case tabs, selected
    }

    /// One damaged tab does not lose the others.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tabs = try values.decode(LossyList<SavedTab>.self, forKey: .tabs).items
        selected = try? values.decode(UUID.self, forKey: .selected)
    }
}
