import Foundation
import Testing
@testable import FoldCore

@MainActor
struct NoteStoreTests {
    @Test func addsSearchesAndRestores() throws {
        let store = NoteStore(fileURL: nil)
        #expect(store.add(text: "x", url: url("about:blank"), title: "", anchor: nil, color: .yellow) == nil)
        let anchor = TextAnchor(exact: "Crème brûlée", prefix: "", suffix: "")
        let note = try #require(store.add(text: "dessert idea", url: url("https://food.example/a"),
                                          title: "Recipes", anchor: anchor, color: .pink))
        #expect(store.search("creme DESSERT").count == 1)
        #expect(store.search("creme pizza").isEmpty)
        #expect(store.search("food.example").count == 1)
        store.update(note.id, text: "changed", color: .blue)
        #expect(store.notes(for: note.pageKey).first?.color == .blue)
        store.delete(note.id)
        #expect(store.notes.isEmpty)
        store.restore(note)
        store.restore(note)
        #expect(store.notes.count == 1)
    }

    @Test func markdownGroupsAndEscapes() {
        let store = NoteStore(fileURL: nil)
        store.add(text: "one", url: url("https://a.example/p"), title: "A [draft]",
                  anchor: TextAnchor(exact: "line\nmore", prefix: "", suffix: ""), color: .yellow)
        store.add(text: "two", url: url("https://a.example/p#x"), title: "A [draft]", anchor: nil, color: .yellow)
        #expect(store.pages.count == 1)
        #expect(store.pages.first?.notes.count == 2)
        let text = store.markdown(for: store.notes)
        #expect(text.contains("## [A \\[draft\\]]("))
        #expect(text.contains("> line\n> more"))
    }

    @Test func savedNotesLoadEqual() {
        let file = temporaryFile()
        let first = NoteStore(fileURL: file)
        first.add(text: "kept", url: url("https://a.example"), title: "A", anchor: nil, color: .green)
        #expect(first.saveError == nil)
        #expect(NoteStore(fileURL: file).notes == first.notes)
    }

    @Test func damagedFileIsMovedAside() throws {
        let file = temporaryFile()
        try write("not json", to: file)
        let store = NoteStore(fileURL: file)
        #expect(store.notes.isEmpty)
        #expect(store.saveError == nil)
        let names = try siblings(of: file)
        #expect(names.contains { $0.hasPrefix("store.damaged-") })
        #expect(!names.contains("store.json"))
    }

    @Test func refusesToSaveWhenTheDamagedFileCannotMove() throws {
        // The renamed file would be longer than the file system allows.
        let file = temporaryFile(String(repeating: "a", count: 245) + ".json")
        try write("not json", to: file)
        let store = NoteStore(fileURL: file)
        store.add(text: "x", url: url("https://a.example"), title: "A", anchor: nil, color: .green)
        #expect(store.saveError != nil)
        let kept = try String(contentsOf: file, encoding: .utf8)
        #expect(kept == "not json")
    }

    @Test func oneDamagedRecordKeepsTheOthers() throws {
        let file = temporaryFile()
        let first = NoteStore(fileURL: file)
        first.add(text: "kept", url: url("https://a.example"), title: "A", anchor: nil, color: .green)
        let saved = try String(contentsOf: file, encoding: .utf8)
        try write("[{\"id\":1}," + String(saved.dropFirst()), to: file)
        let store = NoteStore(fileURL: file)
        #expect(store.notes.map { $0.text } == ["kept"])
        #expect(store.loadNotice != nil)
        #expect(try siblings(of: file).contains { $0.hasPrefix("store.damaged-") })
    }

    @Test func unreadableFileIsLeftAlone() throws {
        // A directory exists but cannot be read as a file.
        let file = temporaryFile()
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let store = NoteStore(fileURL: file)
        store.add(text: "x", url: url("https://a.example"), title: "A", anchor: nil, color: .green)
        #expect(store.saveError != nil)
        #expect(try siblings(of: file) == ["store.json"])
    }

    @Test func datesRoundTrip() {
        let date = StoreDate.canonical(Date(timeIntervalSince1970: 1_800_000_000.1234))
        #expect(StoreDate.date(from: StoreDate.string(from: date)) == date)
        #expect(StoreDate.string(from: date).hasSuffix(".123Z"))
    }

    @Test func valueTypesRoundTrip() throws {
        #expect(HighlightColor.allCases.count == 4)
        let anchor = TextAnchor(exact: "a", prefix: "b", suffix: "c")
        let data = try JSONEncoder().encode(anchor)
        let copy = try JSONDecoder().decode(TextAnchor.self, from: data)
        #expect(copy == anchor)
        let key = try #require(PageKey(url("https://a.example")))
        let page = NotedPage(key: key, url: url("https://a.example"), title: "A", notes: [], updatedAt: Date())
        #expect(page.id == key.value)
    }
}
