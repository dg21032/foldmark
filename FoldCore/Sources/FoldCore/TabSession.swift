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
}
