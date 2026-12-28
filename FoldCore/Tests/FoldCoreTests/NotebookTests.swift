import Foundation
import Testing
@testable import FoldCore

@MainActor
struct NotebookTests {
    private let page = url("https://a.example/story")

    private func add(_ store: NoteStore, _ text: String, quote: String? = nil) throws -> Note {
        try #require(store.add(text: text, url: page, title: "Story",
                               anchor: quote.map { TextAnchor(exact: $0, prefix: "", suffix: "") }, color: .yellow))
    }

    @Test func notesFromOlderVersionsLoad() throws {
        let file = temporaryFile()
        try write("""
            [{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","pageKey":\(keyJSON()),"pageURL":"https://a.example/story",
              "pageTitle":"Story","text":"old","color":"pink","createdAt":"2026-12-01T10:00:00.000Z","updatedAt":"2026-12-01T10:00:00.000Z"}]
            """, to: file)
        let note = try #require(NoteStore(fileURL: file).notes.first)
        #expect(note.text == "old" && note.kind == .note && note.comments.isEmpty && !note.isPinned)
    }

    private func keyJSON() throws -> String {
        let data = try JSONEncoder().encode(try #require(PageKey(page)))
        return String(decoding: data, as: UTF8.self)
    }

    @Test func partsFollowKindAndSections() throws {
        let store = NoteStore(fileURL: nil)
        let key = try #require(PageKey(page))
        let plain = try add(store, "plain")
        _ = try add(store, "", quote: "passage")
        store.keep(.summary, heading: "Brief", text: "short", url: page, title: "Story")
        store.keep(.answer, heading: "Why?", text: "because", url: page, title: "Story")
        #expect(store.parts(for: key).map { $0.title } == ["Summary", "Notes", "Highlights", "Questions"])
        let section = try #require(store.addSection("  Sources ", to: key))
        #expect(store.parts(for: key).map { $0.title } == ["Summary", "Sources", "Notes", "Highlights", "Questions"])
        store.move(plain.id, toSection: section)
        #expect(store.parts(for: key)[1].notes.map { $0.id } == [plain.id])
        #expect(!store.parts(for: key).contains { $0.title == "Notes" })
        store.deleteSection(section, on: key)
        #expect(store.parts(for: key).map { $0.title } == ["Summary", "Notes", "Highlights", "Questions"])
    }

    @Test func newerResultsReplaceOlderUnlessEdited() throws {
        let store = NoteStore(fileURL: nil)
        let first = try #require(store.keep(.summary, heading: "Brief", text: "one", url: page, title: "Story"))
        store.addComment("useful", to: first.id)
        let second = try #require(store.keep(.summary, heading: "Brief", text: "two", url: page, title: "Story"))
        #expect(store.notes.map { $0.text } == ["two"])
        #expect(second.comments.map { $0.text } == ["useful"])
        Thread.sleep(forTimeInterval: 0.01)
        store.update(second.id, text: "mine", color: .yellow)
        store.keep(.summary, heading: "Brief", text: "three", url: page, title: "Story")
        #expect(Set(store.notes.map { $0.text }) == ["mine", "three"])
    }

    @Test func arrangingByHand() throws {
        let store = NoteStore(fileURL: nil)
        let key = try #require(PageKey(page))
        let a = try add(store, "a"), b = try add(store, "b"), c = try add(store, "c")
        store.move(a.id, before: c.id)
        store.move(b.id, before: a.id)
        #expect(store.parts(for: key)[0].notes.map { $0.text } == ["b", "a", "c"])
        store.setPinned(c.id, true)
        #expect(store.parts(for: key)[0].notes.map { $0.text } == ["c", "b", "a"])
        let highlight = try add(store, "h", quote: "passage")
        store.move(highlight.id, before: a.id)
        #expect(store.parts(for: key).count == 2)
        store.setPinned(c.id, false)
        store.setSort(.color, for: key)
        #expect(store.notes.allSatisfy { $0.order == nil })
    }

    @Test func highlightsFollowThePage() throws {
        let store = NoteStore(fileURL: nil)
        let key = try #require(PageKey(page))
        let low = try add(store, "low", quote: "z"), high = try add(store, "high", quote: "a")
        store.setPlaces([(id: high.id, heading: "Intro"), (id: low.id, heading: nil)])
        #expect(store.parts(for: key)[0].notes.map { $0.text } == ["high", "low"])
        #expect(store.note(high.id)?.heading == "Intro")
        #expect(store.note(high.id)?.updatedAt == high.updatedAt)
    }

    @Test func arrangementIsSaved() throws {
        let file = temporaryFile()
        let key = try #require(PageKey(page))
        let store = NoteStore(fileURL: file)
        _ = try add(store, "kept")
        let folder = try #require(store.addFolder("Work"))
        store.setFolder(folder, for: key)
        store.addSection("Quotes", to: key)
        store.setCollapsed(["notes"], true, for: key)
        let again = NoteStore(fileURL: file)
        #expect(again.folders.map { $0.name } == ["Work"])
        #expect(again.record(for: key) == store.record(for: key))
        #expect(again.search("work").count == 1)
        again.deleteFolder(folder)
        #expect(again.record(for: key).folderID == nil)
        #expect(again.saveError == nil)
    }

    @Test func exportHasSectionsAndComments() throws {
        let store = NoteStore(fileURL: nil)
        let note = try add(store, "thought #idea")
        _ = try add(store, "", quote: "passage")
        store.addComment("check #later", to: note.id)
        let text = store.markdown(for: store.notes)
        #expect(text.contains("### Notes") && text.contains("### Highlights") && text.contains("- Comment: check #later"))
        #expect(store.tags.map { $0.name } == ["idea", "later"])
        #expect(store.search("#later").count == 1)
    }

    @Test func readsMarkdown() {
        let blocks = NoteMarkdown.blocks(in: "# Title\n\n- one\n  - two\n- [x] done\n- [ ] open\n3. third\n> said\nplain #1")
        #expect(blocks.map { $0.kind } == [.heading(1), .bullet, .bullet, .task(done: true), .task(done: false), .numbered(3), .quote, .paragraph])
        #expect(blocks[2].depth == 1 && blocks[4].id == 5 && blocks[0].text == "Title")
        #expect(NoteMarkdown.togglingTask(in: "a\n- [ ] b", line: 1) == "a\n- [x] b")
        #expect(NoteMarkdown.togglingTask(in: "a\n- [x] b", line: 1) == "a\n- [ ] b")
        #expect(NoteMarkdown.togglingTask(in: "a [ ]", line: 0) == "a [ ]")
    }

    @Test func plainText() {
        #expect(NoteMarkdown.plain("## Friday\n- [x] **Read** it\n\nDone") == "Friday, Read it, Done")
    }

    @Test func findsTags() {
        #expect(NoteMarkdown.tags(in: "#Work and #to-read, #3 https://a.example/#top a#b ## Heading #work.") == ["work", "to-read"])
    }

    @Test func formats() {
        typealias Edit = NoteMarkdown.Edit
        let bold = NoteMarkdown.applying(.bold, to: Edit(text: "a word", selection: 2..<6))
        #expect(bold == Edit(text: "a **word**", selection: 4..<8))
        #expect(NoteMarkdown.applying(.bold, to: bold) == Edit(text: "a word", selection: 2..<6))
        let list = NoteMarkdown.applying(.bullet, to: Edit(text: "x\none\ntwo", selection: 2..<9))
        #expect(list.text == "x\n- one\n- two")
        #expect(NoteMarkdown.applying(.task, to: list).text == "x\n- [ ] one\n- [ ] two")
        #expect(NoteMarkdown.applying(.bullet, to: list).text == "x\none\ntwo")
        #expect(NoteMarkdown.applying(.numbered, to: Edit(text: "", selection: 0..<0)) == Edit(text: "1. ", selection: 3..<3))
    }

    @Test func returnContinuesLists() {
        typealias Edit = NoteMarkdown.Edit
        let more = NoteMarkdown.continuingList(from: "- [x] a", to: Edit(text: "- [x] a\n", selection: 8..<8))
        #expect(more == Edit(text: "- [x] a\n- [ ] ", selection: 14..<14))
        let done = NoteMarkdown.continuingList(from: "- a\n- ", to: Edit(text: "- a\n- \n", selection: 7..<7))
        #expect(done == Edit(text: "- a\n", selection: 4..<4))
        #expect(NoteMarkdown.continuingList(from: "a", to: Edit(text: "a\n", selection: 2..<2)) == nil)
        #expect(NoteMarkdown.continuingList(from: "1. a", to: Edit(text: "1. a\n", selection: 5..<5))?.text == "1. a\n2. ")
    }
}
