import Foundation
import Testing
@testable import FoldCore

private func visible(_ text: String) -> String {
    return text.filter { !$0.isWhitespace }
}

struct TextChunkerTests {
    @Test(arguments: [1, 5, 12, 40, 1000])
    func losesNothing(limit: Int) {
        let text = "First one. Second sentence here!\n\nAnother paragraph withaverylongunbrokenword. 日本語。テスト。"
        let chunks = TextChunker.chunks(text, maxCharacters: limit)
        #expect(chunks.allSatisfy { $0.count <= limit })
        #expect(visible(chunks.joined()) == visible(text))
    }

    @Test func prefersParagraphs() {
        #expect(TextChunker.chunks("aaaa\n\nbbbb", maxCharacters: 6) == ["aaaa", "bbbb"])
        #expect(TextChunker.chunks(" \n ", maxCharacters: 6).isEmpty)
    }
}

struct QuoteVerifierTests {
    @Test func returnsSourceWording() {
        let text = "He said “the  results — so far — are\nPROMISING” on Monday."
        #expect(QuoteVerifier.find("the results - so far - are promising", in: text)
                == "the  results — so far — are\nPROMISING")
        #expect(QuoteVerifier.find("\"the results - so far\"", in: text) == "the  results — so far")
    }

    @Test func handlesLengthChangingFolds() {
        let text = "İstanbul is big… really big indeed"
        #expect(QuoteVerifier.find("big... really big", in: text) == "big… really big")
        #expect(QuoteVerifier.find("is big...", in: "Cafe\u{301} is big… ok") == nil)
        #expect(QuoteVerifier.find("Caf\u{E9} is big", in: "Cafe\u{301} is big") == "Cafe\u{301} is big")
    }

    @Test func rejectsAbsentAndShort() {
        #expect(QuoteVerifier.find("two words", in: "two words here") == nil)
        #expect(QuoteVerifier.find("not in the text", in: "something else entirely") == nil)
        #expect(QuoteVerifier.find("he cat sat", in: "the cat sat") == nil)
    }
}

struct QuoteIndexTests {
    @Test func spacelessScriptsNeedEightLetters() {
        let index = QuoteIndex("政府は来年度の予算案を閣議決定した。")
        #expect(index.find("来年度の予算案を閣議") == "来年度の予算案を閣議")
        #expect(index.find("予算案") == nil)
        let thai = QuoteIndex("รัฐบาลอนุมัติงบประมาณแล้ว")
        #expect(thai.find("อนุมัติงบประมาณ") == "อนุมัติงบประมาณ")
    }

    @Test func oneIndexAnswersManyQuotes() {
        let index = QuoteIndex("The council voted five to two.")
        #expect(index.find("voted five to") == "voted five to")
        #expect(index.find("Council VOTED five") == "council voted five")
    }
}

struct ModelTests {
    @Test func articleDecodesFromTheScript() throws {
        let json = #"{"url":"https://a.example","title":"T","text":"x","access":"paid","wordCount":1,"isArticle":true}"#
        let article = try JSONDecoder().decode(Article.self, from: Data(json.utf8))
        #expect(article.access == .paid)
        #expect(article.byline.isEmpty)
    }

    @Test func tabSessionRoundTrips() throws {
        let tab = SavedTab(id: UUID(), url: url("https://a.example"), title: "A")
        let session = TabSession(tabs: [tab], selected: tab.id)
        let copy = try JSONDecoder().decode(TabSession.self, from: JSONEncoder().encode(session))
        #expect(copy.tabs == [tab])
        #expect(copy.selected == tab.id)
    }

    @Test func damagedSessionIsKeptAside() throws {
        let file = temporaryFile()
        try write(#"{"tabs":[{"id":1},{"id":"6F1B9C3E-2E55-4C9B-9B1E-1C2D3E4F5A6B","url":"https://a.example","title":"A"}]}"#, to: file)
        let loaded = TabSession.load(from: file)
        #expect(loaded.session?.tabs.map { $0.title } == ["A"])
        #expect(loaded.session?.dropped == 1)
        #expect(loaded.writable)
        #expect(loaded.notice != nil)
        #expect(try siblings(of: file).contains { $0.hasPrefix("store.damaged-") })
    }

    @Test func readerDocumentEscapesAndSetsPolicy() {
        let article = Article(url: "https://a.example", title: "<script>x</script>", byline: "A & B",
                              lang: "en\" onload=\"x", text: "t", html: "<p>Body</p>")
        let html = ReaderDocument.html(for: article)
        #expect(html.contains("<head>\n<meta http-equiv=\"Content-Security-Policy\""))
        #expect(html.contains("default-src 'none'"))
        #expect(!html.contains("<script>"))
        #expect(html.contains("A &amp; B"))
        #expect(html.contains("lang=\"en&quot; onload=&quot;x\""))
        #expect(html.contains("<p>Body</p>"))
    }
}
