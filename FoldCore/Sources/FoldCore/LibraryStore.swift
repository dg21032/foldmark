import Foundation
import Observation

public struct VisitedPage: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public var title: String
    public var date: Date

    public init(id: UUID = UUID(), url: URL, title: String, date: Date) {
        self.id = id
        self.url = url
        self.title = title
        self.date = date
    }
}

private struct LibraryData: Encodable {
    var history: [VisitedPage]
    var bookmarks: [VisitedPage]
}

private struct LoadedLibrary: Decodable, PartialRecords {
    var history: LossyList<VisitedPage>?
    var bookmarks: LossyList<VisitedPage>?

    var dropped: Int {
        return (history?.dropped ?? 0) + (bookmarks?.dropped ?? 0)
    }
}

private struct Suggestion {
    let page: VisitedPage
    let rank: Int
    let order: Int
}

@MainActor
@Observable
public final class LibraryStore {
    /// Newest first, at most 2000, one entry per page per day.
    public private(set) var history: [VisitedPage] = []
    public private(set) var bookmarks: [VisitedPage] = []
    public private(set) var saveError: String?
    /// Set when loading the saved file went wrong.
    public private(set) var loadNotice: String?

    private static let historyLimit: Int = 2000

    private let file: JSONFile
    private let blocked: String?

    public init(fileURL: URL?) {
        let file = JSONFile(url: fileURL)
        let loaded = file.load(LoadedLibrary.self)
        self.file = file
        self.blocked = loaded.blocked
        self.history = loaded.value?.history?.items ?? []
        self.bookmarks = loaded.value?.bookmarks?.items ?? []
        self.saveError = loaded.blocked
        self.loadNotice = loaded.notice
    }

    public func recordVisit(url: URL, title: String) {
        recordVisit(url: url, title: title, date: StoreDate.now())
    }

    func recordVisit(url: URL, title: String, date: Date) {
        guard let key = PageKey(url) else {
            return
        }
        var id: UUID = UUID()
        var newTitle: String = title
        let existing: Int? = history.firstIndex { (page: VisitedPage) -> Bool in
            return Calendar.current.isDate(page.date, inSameDayAs: date) && PageKey(page.url) == key
        }
        if let index = existing {
            let old: VisitedPage = history.remove(at: index)
            id = old.id
            if newTitle.isEmpty {
                newTitle = old.title
            }
        }
        history.insert(VisitedPage(id: id, url: url, title: newTitle, date: date), at: 0)
        if history.count > LibraryStore.historyLimit {
            history.removeLast(history.count - LibraryStore.historyLimit)
        }
        persist()
    }

    public func clearHistory() {
        history = []
        persist()
    }

    public func clearHistory(since start: Date) {
        history.removeAll { $0.date >= start }
        persist()
    }

    public func deleteHistory(_ id: UUID) {
        history.removeAll { $0.id == id }
        persist()
    }

    public func isBookmarked(_ url: URL) -> Bool {
        guard let key = PageKey(url) else {
            return false
        }
        return bookmarks.contains { PageKey($0.url) == key }
    }

    public func toggleBookmark(url: URL, title: String) {
        guard let key = PageKey(url) else {
            return
        }
        if isBookmarked(url) {
            bookmarks.removeAll { PageKey($0.url) == key }
        } else {
            bookmarks.insert(VisitedPage(url: url, title: title, date: StoreDate.now()), at: 0)
        }
        persist()
    }

    public func renameBookmark(_ id: UUID, title: String) {
        let name: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = bookmarks.firstIndex(where: { $0.id == id }) else {
            return
        }
        bookmarks[index].title = name
        persist()
    }

    /// Offsets as SwiftUI's `onMove` gives them: the destination counts the moved rows.
    public func moveBookmarks(from source: IndexSet, to destination: Int) {
        let valid: [Int] = source.filter { bookmarks.indices.contains($0) }
        let moved: [VisitedPage] = valid.map { bookmarks[$0] }
        let place: Int = destination - valid.filter { $0 < destination }.count
        for index in valid.sorted(by: >) {
            bookmarks.remove(at: index)
        }
        bookmarks.insert(contentsOf: moved, at: min(max(place, 0), bookmarks.count))
        persist()
    }

    /// Host prefix first, then title word prefix, then anything containing the text.
    public func suggestions(for query: String, limit: Int) -> [VisitedPage] {
        var wanted: String = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://", "www."] where wanted.hasPrefix(prefix) {
            wanted = String(wanted.dropFirst(prefix.count))
        }
        if wanted.isEmpty || limit <= 0 {
            return []
        }
        var best: [PageKey: Suggestion] = [:]
        // Bookmarks come first, so they win ties.
        for (order, page) in (bookmarks + history).enumerated() {
            guard let key = PageKey(page.url), let rank = LibraryStore.rank(page, query: wanted) else {
                continue
            }
            if let current = best[key], current.rank <= rank {
                continue
            }
            best[key] = Suggestion(page: page, rank: rank, order: order)
        }
        let sorted: [Suggestion] = best.values.sorted { (a: Suggestion, b: Suggestion) -> Bool in
            if a.rank != b.rank {
                return a.rank < b.rank
            }
            return a.order < b.order
        }
        return sorted.prefix(limit).map { $0.page }
    }

    private static func rank(_ page: VisitedPage, query: String) -> Int? {
        let address: String = PageKey(page.url)?.value.lowercased() ?? ""
        if address.hasPrefix(query) {
            return 0
        }
        let title: String = page.title.lowercased()
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if title.hasPrefix(query) || words.contains(where: { $0.hasPrefix(query) }) {
            return 1
        }
        if title.contains(query) || page.url.absoluteString.lowercased().contains(query) {
            return 2
        }
        return nil
    }

    private func persist() {
        if let blocked = blocked {
            saveError = blocked
            return
        }
        saveError = file.save(LibraryData(history: history, bookmarks: bookmarks))
    }
}
