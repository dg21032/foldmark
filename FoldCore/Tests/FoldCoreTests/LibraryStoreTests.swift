import Foundation
import Testing
@testable import FoldCore

@MainActor
struct LibraryStoreTests {
    @Test func onePagePerDay() {
        let store = LibraryStore(fileURL: nil)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        store.recordVisit(url: url("https://a.example/"), title: "A", date: now)
        store.recordVisit(url: url("https://www.a.example/#x"), title: "", date: now)
        #expect(store.history.count == 1)
        #expect(store.history.first?.title == "A")
        store.recordVisit(url: url("https://a.example/"), title: "A", date: now.addingTimeInterval(3 * 86_400))
        #expect(store.history.count == 2)
        store.deleteHistory(store.history[0].id)
        #expect(store.history.count == 1)
        store.clearHistory()
        #expect(store.history.isEmpty)
    }

    @Test func ranksSuggestions() {
        let store = LibraryStore(fileURL: nil)
        store.recordVisit(url: url("https://other.example/appl"), title: "Pineapple")
        store.recordVisit(url: url("https://blog.example/1"), title: "My apple pie")
        store.recordVisit(url: url("https://apple.com/"), title: "Apple")
        store.toggleBookmark(url: url("https://apple.com/"), title: "Apple bookmark")
        let found = store.suggestions(for: "appl", limit: 10)
        #expect(found.map { $0.title } == ["Apple bookmark", "My apple pie", "Pineapple"])
        #expect(store.suggestions(for: "appl", limit: 1).count == 1)
        #expect(store.suggestions(for: "", limit: 5).isEmpty)
    }

    @Test func bookmarksPersist() {
        let file = temporaryFile()
        let store = LibraryStore(fileURL: file)
        store.toggleBookmark(url: url("https://a.example"), title: "A")
        #expect(LibraryStore(fileURL: file).isBookmarked(url("http://a.example/")))
        #expect(LibraryStore(fileURL: file).bookmarks == store.bookmarks)
        store.toggleBookmark(url: url("https://a.example"), title: "A")
        #expect(store.bookmarks.isEmpty)
    }
}
