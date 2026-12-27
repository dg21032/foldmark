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

    static func addSites(to library: LibraryStore) {
        for (name, address) in [("Wikipedia", "https://www.wikipedia.org"), ("The Harrowgate Ledger", "https://example.com"),
                                ("Weather", "https://weather.example"), ("Maps", "https://maps.example"),
                                ("Recipes", "https://recipes.example")] {
            if let url = URL(string: address) { library.toggleBookmark(url: url, title: name) }
        }
    }
}
