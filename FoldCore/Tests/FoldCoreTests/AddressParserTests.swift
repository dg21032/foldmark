import Foundation
import Testing
@testable import FoldCore

struct AddressParserTests {
    @Test(arguments: [
        ("apple.com", "https://apple.com"),
        ("apple.com/iphone", "https://apple.com/iphone"),
        ("localhost:3000", "http://localhost:3000"),
        ("192.168.1.1", "http://192.168.1.1"),
        ("8.8.8.8", "https://8.8.8.8"),
        ("http://x", "http://x"),
        ("about:blank", "about:blank")
    ])
    func loadsAddresses(input: String, expected: String) {
        #expect(AddressParser.destination(for: input, search: .duckDuckGo)?.absoluteString == expected)
    }

    @Test(arguments: [
        "what is swift.", "node.js tutorial", "node.js", "foo.bar baz", "c++", "🍕", "user@host.com",
        "javascript:alert(1)", "data:text/html,hi", "file:///etc/passwd", "file:", "swift.", "3.14"
    ])
    func searches(input: String) {
        let result = AddressParser.destination(for: input, search: .duckDuckGo)
        #expect(result?.host == "duckduckgo.com")
    }

    @Test func emptyIsNil() {
        #expect(AddressParser.destination(for: "  ", search: .google) == nil)
    }

    @Test func enginesEncodePlus() {
        for engine in SearchEngine.allCases {
            #expect(engine.url(for: "c++ &").absoluteString.hasSuffix("q=c%2B%2B%20%26"))
            #expect(!engine.name.isEmpty)
            #expect(engine.id == engine.rawValue)
        }
    }
}
