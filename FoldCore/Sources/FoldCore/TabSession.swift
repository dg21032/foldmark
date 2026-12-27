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
    /// Tabs that could not be read back. Not saved.
    public private(set) var dropped: Int = 0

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
        let list = try values.decode(LossyList<SavedTab>.self, forKey: .tabs)
        tabs = list.items
        dropped = list.dropped
        selected = try? values.decode(UUID.self, forKey: .selected)
    }
}

extension TabSession: PartialRecords {}

extension TabSession {
    /// Reads a saved session. A file with damage is preserved beside the original before anything
    /// is saved over it; `writable` is false when it must be left alone.
    public static func load(from fileURL: URL) -> (session: TabSession?, writable: Bool, notice: String?) {
        let loaded: LoadResult<TabSession> = JSONFile(url: fileURL).load(TabSession.self)
        return (loaded.value, loaded.blocked == nil, loaded.notice)
    }
}
