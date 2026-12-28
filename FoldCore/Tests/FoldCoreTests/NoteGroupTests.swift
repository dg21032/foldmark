import Foundation
import Testing
@testable import FoldCore

@MainActor
struct NoteGroupTests {
    private func add(_ store: NoteStore, _ address: String, path: [String] = [], labels: [String] = []) throws -> PageKey {
        let page = url(address)
        store.add(text: "x", url: page, title: page.lastPathComponent, anchor: nil, color: .yellow)
        let key = try #require(PageKey(page))
        store.setTopics(PageTopics(path: path, labels: labels), for: key)
        return key
    }

    /// "Wikipedia[Bird[Owl(Snowy_owl)] (House_sparrow)]", pages in brackets, by name.
    private func outline(_ group: NoteGroup) -> String {
        let inner = group.groups.map { outline($0) }
        let pages = group.pages.map { $0.title }.sorted()
        return group.title + "[" + (inner + (pages.isEmpty ? [] : ["(" + pages.joined(separator: " ") + ")"])).joined(separator: " ") + "]"
    }

    private func outline(_ store: NoteStore) -> [String] { store.siteGroups(of: store.pages).groups.map { outline($0) } }

    private func wikipedia(_ store: NoteStore) throws {
        let birds = ["Animal", "Chordate", "Bird"]
        _ = try add(store, "https://en.wikipedia.org/wiki/Snowy_owl", path: birds + ["Owl", "Strigidae", "Horned owl"])
        _ = try add(store, "https://en.m.wikipedia.org/wiki/Western_barn_owl", path: birds + ["Owl", "Tytonidae"])
        _ = try add(store, "https://en.wikipedia.org/wiki/House_sparrow", path: birds + ["Passerine", "Passer"])
        _ = try add(store, "https://en.wikipedia.org/wiki/Bird_migration", labels: ["Bird migration", "Birds", "Navigation"])
        _ = try add(store, "https://en.wikipedia.org/wiki/Sourdough", labels: ["Sourdough breads", "Fermented foods", "Yeast breads"])
        _ = try add(store, "https://en.wikipedia.org/wiki/Baguette", labels: ["French breads", "Yeast breads", "Types of food"])
    }

    @Test func topicsNestFromBroadToSpecific() throws {
        let store = NoteStore(fileURL: nil)
        try wikipedia(store)
        #expect(outline(store) == ["Wikipedia[Bird[Owl[(Snowy_owl Western_barn_owl)] (Bird_migration House_sparrow)] Yeast breads[(Baguette Sourdough)]]"])
    }

    @Test func broadCategoriesSitAboveNarrowOnes() throws {
        let store = NoteStore(fileURL: nil)
        let base = "https://en.wikipedia.org/wiki/"
        _ = try add(store, base + "Swift", labels: ["Programming languages created in 2014", "Apple software"])
        _ = try add(store, base + "Objective-C", labels: ["Programming languages created in 1984", "Apple software"])
        _ = try add(store, base + "Rust", labels: ["Programming languages created in 2015"])
        #expect(outline(store) == ["Wikipedia[Programming languages[Apple software[(Objective-C Swift)] (Rust)]]"])
    }

    @Test func addressesHelpWhenPagesSayNothing() throws {
        let store = NoteStore(fileURL: nil)
        _ = try add(store, "https://news.example/en/world/2026/12/28/ferry-stops")
        _ = try add(store, "https://news.example/en/world/harbour-opens")
        _ = try add(store, "https://news.example/en/science/owls-return")
        _ = try add(store, "https://alone.example/a/b")
        #expect(outline(store) == ["news.example[World[(ferry-stops harbour-opens)] (owls-return)]"])
        #expect(store.siteGroups(of: store.pages).loose.map { $0.title } == ["b"])
    }

    @Test func peopleHaveTheLastWord() throws {
        let store = NoteStore(fileURL: nil)
        try wikipedia(store)
        let sparrow = try #require(PageKey(url("https://en.wikipedia.org/wiki/House_sparrow")))
        store.setGroup(["Bird", "Garden"], for: sparrow)
        #expect(outline(store)[0].contains("Garden[(House_sparrow)]"))
        let bird = try #require(store.siteGroups(of: store.pages).groups[0].groups.first { $0.title == "Bird" })
        store.renameGroup(bird, to: "Birds I like")
        #expect(outline(store)[0].contains("Birds I like[Garden[(House_sparrow)] Owl[(Snowy_owl Western_barn_owl)] (Bird_migration)]"))
        // A bird that comes later joins the renamed group.
        _ = try add(store, "https://en.wikipedia.org/wiki/Robin", path: ["Animal", "Chordate", "Bird", "Thrush"])
        #expect(outline(store)[0].contains("Birds I like[Garden[(House_sparrow)] Owl[(Snowy_owl Western_barn_owl)] (Bird_migration Robin)]"))
        store.setGroup(nil, for: sparrow)
        #expect(!outline(store)[0].contains("Garden"))
        #expect(store.search("owl snowy").count == 1)
    }

    /// Arrangements saved by build 6 have no names for topics.
    @Test func olderArrangementsLoad() throws {
        let file = temporaryFile()
        let folder = UUID()
        try write("{\"folders\":[{\"id\":\"\(folder.uuidString)\",\"name\":\"Work\"}],\"pages\":{}}",
                  to: file.deletingPathExtension().appendingPathExtension("organizer").appendingPathExtension("json"))
        let store = NoteStore(fileURL: file)
        #expect(store.folders.map { $0.name } == ["Work"] && store.loadNotice == nil)
    }

    @Test func foldersNest() throws {
        let file = temporaryFile()
        let store = NoteStore(fileURL: file)
        let key = try add(store, "https://a.example/x")
        let science = try #require(store.addFolder("Science"))
        let birds = try #require(store.addFolder("Birds", in: science))
        let owls = try #require(store.addFolder("Owls", in: birds))
        store.setFolder(owls, for: key)
        store.moveFolder(science, into: owls)
        let again = NoteStore(fileURL: file)
        #expect(again.folderGroups(of: again.pages, includingEmpty: false).groups.map { outline($0) } == ["Science[Birds[Owls[(x)]]]"])
        #expect(again.folderTitle(try #require(again.folders.last)) == "Science / Birds / Owls")
        again.deleteFolder(birds)
        #expect(again.folderGroups(of: again.pages, includingEmpty: false).groups.map { outline($0) } == ["Science[Owls[(x)]]"])
        #expect(again.folderGroups(of: [], includingEmpty: false).groups.isEmpty)
    }
}
