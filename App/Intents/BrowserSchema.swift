import AppIntents
import FoldCore
import Foundation

/// Apple's standard browser actions, so Shortcuts treats Foldmark's favorites like any browser's bookmarks.
@AppEntity(schema: .browser.bookmark)
struct BookmarkEntity {
    static let defaultQuery = BookmarkQuery()

    let id: UUID
    var name: String
    var url: URL

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(url.shownHost ?? "")")
    }

    init(_ page: VisitedPage) {
        id = page.id
        name = page.title.isEmpty ? (page.url.shownHost ?? page.url.absoluteString) : page.title
        url = page.url
    }
}

struct BookmarkQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [BookmarkEntity] {
        AppModel.shared.library.bookmarks.filter { identifiers.contains($0.id) }.map(BookmarkEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [BookmarkEntity] {
        AppModel.shared.library.bookmarks
            .filter { $0.title.localizedCaseInsensitiveContains(string) || $0.url.absoluteString.localizedCaseInsensitiveContains(string) }
            .map(BookmarkEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [BookmarkEntity] {
        AppModel.shared.library.bookmarks.map(BookmarkEntity.init)
    }
}

@AppIntent(schema: .browser.bookmarkURL)
struct BookmarkURLIntent {
    var url: URL
    var name: String?

    @MainActor
    func perform() async throws -> some ReturnsValue<BookmarkEntity> {
        let library = AppModel.shared.library
        guard HostName.webHost(of: url) != nil else {
            throw SiriError(message: "Only web pages can be added to favorites.")
        }
        if !library.isBookmarked(url) {
            library.toggleBookmark(url: url, title: name ?? url.shownHost ?? "")
        }
        guard let key = PageKey(url), let saved = library.bookmarks.first(where: { PageKey($0.url) == key }) else {
            throw SiriError(message: "That page couldn't be added to favorites.")
        }
        return .result(value: BookmarkEntity(saved))
    }
}
