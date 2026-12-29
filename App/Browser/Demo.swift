import FoldCore
import Foundation

/// Data for `-demo`: no files and no network, for UI tests and screenshots.
@MainActor
enum Demo {
    static let sampleURL = URL(string: "https://example.com/news/library-hours")!
    static let blockedURL = URL(string: "https://blocked.example/")!
    static let sampleTitle = "Town library to keep its evening hours"

    static var sampleHTML: String {
        if let url = Bundle.main.url(forResource: "sample", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            return html
        }
        return "<html><body><article><h1>\(sampleTitle)</h1><p>Sample page.</p></article></body></html>"
    }

    static func addNotes(to store: NoteStore) {
        store.add(text: "Check the vote count at the next meeting.", url: sampleURL, title: sampleTitle,
                  anchor: TextAnchor(exact: "voted five to two", prefix: "The council ", suffix: " on Tuesday"),
                  color: .yellow)
        store.add(text: "Compare with last year's budget.", url: sampleURL, title: sampleTitle,
                  anchor: nil, color: .blue)
    }

    /// A few pages, folders and sections, for the full notebook.
    static func addNotebook(to store: NoteStore) {
        guard let page = PageKey(sampleURL) else { return }
        // Store pictures show a written example. Everywhere else the demo says it is one.
        let written = ProcessInfo.processInfo.arguments.contains("-store")
        store.keep(.summary, heading: "Brief summary", text: written
                   ? "The council voted 5 to 2 to keep the library open until eight on weekdays.\n- The extra cost comes from the reserve fund for a year.\n- Staff will report visitor numbers every quarter."
                   : "Sample summary (demo mode, no model ran).\n- The library stays open late.\n- Money comes from the reserve fund.",
                   url: sampleURL, title: sampleTitle)
        store.keep(.answer, heading: "Who voted against it?", text: written ? "The page names one: Councillor Imogen Vale. The vote was five to two." : "Sample answer (demo mode, no model ran).", url: sampleURL, title: sampleTitle)
        let questions = store.addSection("Follow up", to: page)
        let tasks = store.add(text: "## Before Friday\n- [x] Read the report\n- [ ] Call the library #calls\n- [ ] Check the **budget** figures #council",
                              url: sampleURL, title: sampleTitle, anchor: nil, color: .green, section: questions)
        if let tasks { store.addComment("Ask for the hourly numbers too.", to: tasks.id) }
        store.add(text: "", url: sampleURL, title: sampleTitle,
                  anchor: TextAnchor(exact: "six weeks of public comment", prefix: "", suffix: ""), color: .green)
        let folder = store.addFolder("Town council")
        store.setFolder(folder, for: page)
        for (address, title, text) in [("https://ferry.example/times", "Harbour ferry winter times", "Last boat is 21:40 #travel"),
                                       ("https://recipes.example/bread", "Slow sourdough, step by step", "Try with rye next time #baking"),
                                       ("https://council.example/budget", "Council budget papers", "Reserve fund is on page 12 #council")] {
            guard let url = URL(string: address), let key = PageKey(url) else { continue }
            store.add(text: text, url: url, title: title, anchor: nil, color: .blue)
            if address.contains("council") { store.setFolder(folder, for: key) }
            if address.contains("ferry") { store.setPinned(page: key, true) }
        }
        // What these pages really say about themselves.
        let wiki = "https://en.wikipedia.org/wiki/"
        let birds = ["Animal", "Chordate", "Bird"]
        let topics: [(String, String, PageTopics)] = [
            ("Snowy_owl", "Hunts by day in summer", PageTopics(path: birds + ["Owl", "Strigidae"], labels: [])),
            ("Western_barn_owl", "Compare the calls #birds", PageTopics(path: birds + ["Owl", "Tytonidae"], labels: [])),
            ("House_sparrow", "Seen at the feeder #birds", PageTopics(path: birds + ["Passerine"], labels: [])),
            ("Bird_migration", "Most move at night", PageTopics(path: [], labels: ["Ornithology", "Bird flight", "Birds"])),
            ("Sourdough", "Starter needs a week #baking", PageTopics(path: [], labels: ["Sourdough breads", "Fermented foods"])),
            ("Baguette", "Try a wetter dough #baking", PageTopics(path: [], labels: ["French breads", "French cuisine"])),
        ]
        for (name, text, topic) in topics {
            guard let url = URL(string: wiki + name), let key = PageKey(url) else { continue }
            store.add(text: text, url: url, title: name.replacingOccurrences(of: "_", with: " "), anchor: nil, color: .green)
            store.setTopics(topic, for: key)
        }
        let science = store.addFolder("Science")
        let nature = store.addFolder("Nature", in: science)
        if let url = URL(string: wiki + "Bird_migration"), let key = PageKey(url) { store.setFolder(nature, for: key) }
    }

    static func addSites(to library: LibraryStore) {
        for (name, address) in [("Wikipedia", "https://www.wikipedia.org"), ("The Harrowgate Ledger", "https://example.com"),
                                ("Weather", "https://weather.example"), ("Maps", "https://maps.example"),
                                ("Recipes", "https://recipes.example")] {
            if let url = URL(string: address) { library.toggleBookmark(url: url, title: name) }
        }
    }
}
