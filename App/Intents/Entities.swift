import AppIntents
import CoreTransferable
import Foundation
import FoldCore

/// An open page. Private tabs and blocked pages never become one.
struct WebPageEntity: AppEntity, Transferable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Web page"
    static var defaultQuery = WebPageQuery()
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    var id: String
    var title: String
    var text: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(id)")
    }

    var plainText: String {
        [title, id, text].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: { (page: WebPageEntity) -> String in page.plainText })
    }

    @MainActor
    static func exposable(_ tab: BrowserTab) -> Bool {
        guard !tab.isPrivate, tab.verdict == .allow, let url = tab.url, PageKey(url) != nil else { return false }
        return AppModel.shared.features.verdict(for: url) == .allow
    }

    @MainActor
    init?(tab: BrowserTab) {
        guard WebPageEntity.exposable(tab), let url = tab.url else { return nil }
        id = url.absoluteString
        title = tab.title.isEmpty ? (url.host ?? url.absoluteString) : tab.title
        var body = ""
        if let article = tab.article, let source = URL(string: article.url), PageKey(source) == PageKey(url) {
            body = String(article.text.prefix(20_000))
        }
        text = body
    }

    @MainActor
    static func open() -> [WebPageEntity] {
        AppModel.shared.tabs.tabs.compactMap { WebPageEntity(tab: $0) }
    }
}

struct WebPageQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [WebPageEntity] {
        let pages = WebPageEntity.open()
        return identifiers.compactMap { wanted in pages.first { $0.id == wanted } }
    }

    @MainActor
    func entities(matching string: String) async throws -> [WebPageEntity] {
        WebPageEntity.open().filter {
            $0.title.localizedCaseInsensitiveContains(string) || $0.id.localizedCaseInsensitiveContains(string)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [WebPageEntity] {
        WebPageEntity.open()
    }
}

/// A saved note.
struct NoteEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static var defaultQuery = NoteQuery()
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    var id: UUID
    var text: String
    var pageTitle: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(String(text.prefix(80)))", subtitle: "\(pageTitle)")
    }

    init(note: Note) {
        id = note.id
        if note.text.isEmpty {
            text = note.anchor?.exact ?? ""
        } else {
            text = note.text
        }
        pageTitle = note.pageTitle
    }
}

struct NoteQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [NoteEntity] {
        AppModel.shared.notes.notes.filter { identifiers.contains($0.id) }.map { NoteEntity(note: $0) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [NoteEntity] {
        AppModel.shared.notes.search(string).prefix(20).map { NoteEntity(note: $0) }
    }

    @MainActor
    func suggestedEntities() async throws -> [NoteEntity] {
        AppModel.shared.notes.notes.prefix(10).map { NoteEntity(note: $0) }
    }
}
