import Foundation
import Testing
@testable import FoldCore

struct PageKeyTests {
    @Test func youTubeVariantsShareAKey() {
        let a = PageKey(url("https://m.youtube.com/watch?v=X&t=5&utm_source=a#c"))
        let b = PageKey(url("http://www.youtube.com/watch?v=X"))
        #expect(a != nil)
        #expect(a == b)
        #expect(a?.value == "youtube.com/watch?v=X")
    }

    @Test func twitterIsX() {
        #expect(PageKey(url("https://mobile.twitter.com/a/status/1")) == PageKey(url("https://x.com/a/status/1")))
    }

    @Test func keepsMeaningAndCase() {
        #expect(PageKey(url("https://example.com/A?t=1&id=2"))?.value == "example.com/A?id=2&t=1")
        #expect(PageKey(url("https://example.com/a")) != PageKey(url("https://example.com/A")))
        #expect(PageKey(url("https://example.com:443/"))?.value == "example.com")
        #expect(PageKey(url("https://example.com:8443/index.html"))?.value == "example.com:8443/index.html")
    }

    @Test func escapesAreStable() {
        #expect(PageKey(url("https://example.com/%7ea%2fb"))?.value == "example.com/~a%2Fb")
    }

    @Test func rejectsOtherSchemes() {
        #expect(PageKey(url("file:///etc/hosts")) == nil)
        #expect(PageKey(url("about:blank")) == nil)
        #expect(PageKey(url("https:///path")) == nil)
    }
}
