import Foundation
import Testing
@testable import FoldCore

private let testCatalog = FeatureCatalog(
    sites: [
        Site(id: "video", name: "Video", symbol: "play", hosts: ["youtube.com"], features: [
            SiteFeature(id: "video.shorts", name: "Shorts", detail: "d", defaultBanned: true,
                        hide: [".shorts"], hideContaining: [TextRule(scope: "div", pattern: "^Shorts")],
                        blockPaths: [PathRule(pattern: "^/shorts(/|$)", redirectTo: "/")]),
            SiteFeature(id: "video.loop", name: "Loop", detail: "d", defaultBanned: true,
                        blockPaths: [PathRule(pattern: "^/a$", redirectTo: "/b"),
                                     PathRule(pattern: "^/b$", redirectTo: "/a")])
        ])
    ],
    global: [
        GlobalFeature(id: "global.autoplay", name: "Autoplay", detail: "d", symbol: "s", defaultBanned: true)
    ])

@MainActor
struct FeatureStoreTests {
    @Test func blocksPathsAndRedirects() {
        let store = FeatureStore(fileURL: nil, catalog: testCatalog)
        #expect(store.verdict(for: url("https://m.youtube.com/shorts/abc"))
                == .featureBlocked(id: "video.shorts", name: "Shorts", redirectTo: url("https://m.youtube.com/")))
        #expect(store.verdict(for: url("https://youtube.com/watch?v=1")) == .allow)
        #expect(store.verdict(for: url("https://youtube.com/a"))
                == .featureBlocked(id: "video.loop", name: "Loop", redirectTo: nil))
    }

    @Test func blockedHostsCoverSubdomains() {
        let store = FeatureStore(fileURL: nil, catalog: testCatalog)
        store.blockHost("https://www.Example.com/x")
        #expect(store.blockedHosts == ["example.com"])
        #expect(store.verdict(for: url("https://news.example.com")) == .siteBlocked(host: "example.com"))
        #expect(store.verdict(for: url("https://notexample.com")) == .allow)
        store.unblockHost("example.com")
        #expect(store.verdict(for: url("https://example.com")) == .allow)
    }

    @Test func pausingKeepsBlocking() {
        let store = FeatureStore(fileURL: nil, catalog: testCatalog)
        store.addRule(selector: "#ad", label: "Ad", host: "www.youtube.com")
        let page = url("https://youtube.com/")
        #expect(store.config(for: page).hide == [".shorts", "#ad"])
        let before = store.revision
        store.setPaused(true, host: "youtube.com")
        #expect(store.revision == before + 1)
        let config = store.config(for: page)
        #expect(config.hide.isEmpty)
        #expect(config.hideContaining.isEmpty)
        #expect(!config.blockPaths.isEmpty)
        #expect(config.stopAutoplay)
        store.setPaused(false, host: "youtube.com")
        store.removeRule(store.customRules[0].id)
        #expect(store.customRules.isEmpty)
    }

    @Test func paidAndTemporaryRules() throws {
        let file = temporaryFile()
        let store = FeatureStore(fileURL: file, catalog: testCatalog)
        store.addRule(selector: "#saved", label: "s", host: "youtube.com")
        store.addTemporaryRule(selector: "#private", label: "p", host: "youtube.com")
        let page = url("https://youtube.com/")
        #expect(store.config(for: page).hide == [".shorts", "#saved"])
        #expect(store.config(for: page, isPrivate: true).hide == [".shorts", "#saved", "#private"])
        #expect(store.config(for: page, isPaid: true, isPrivate: true).hide == [".shorts"])
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(!saved.contains("#private"))
        store.clearTemporaryRules()
        #expect(store.temporaryRules.isEmpty)
    }

    @Test func mobilePrefixIsOnlyAnAliasOnCatalogSites() {
        let store = FeatureStore(fileURL: nil, catalog: testCatalog)
        store.blockHost("m.github.io")
        #expect(store.blockedHosts == ["m.github.io"])
        #expect(store.verdict(for: url("https://other.github.io")) == .allow)
        #expect(HostName.canonical("m.youtube.com") == "youtube.com")
        #expect(HostName.canonical("www.example.com") == "example.com")
        #expect(HostName.canonical("amp.example.com") == "amp.example.com")
    }

    @Test func persistsOnlyDifferences() throws {
        let file = temporaryFile()
        let store = FeatureStore(fileURL: file, catalog: testCatalog)
        #expect(store.delaysLoosening)
        store.setBanned(false, featureID: "video.shorts")
        store.delaysLoosening = false
        let again = FeatureStore(fileURL: file, catalog: testCatalog)
        #expect(!again.isBanned("video.shorts"))
        #expect(!again.delaysLoosening)
        again.setBanned(true, featureID: "video.shorts")
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(!saved.contains("video.shorts"))
        #expect(FeatureStore.loosenDelay == 20)
    }

    @Test func unknownPageGetsGlobalsOnly() {
        let store = FeatureStore(fileURL: nil, catalog: testCatalog)
        #expect(store.config(for: nil) == RuleConfig(stopAutoplay: true))
    }
}

struct RuleConfigTests {
    @Test func jsonIsSafeAndComplete() throws {
        let config = RuleConfig(hide: ["</script>\u{2028}&"],
                                blockPaths: [RuleConfig.BlockedPath(id: "a", pattern: "^/x", redirectTo: nil)])
        let json = config.json
        #expect(!json.contains("<"))
        #expect(!json.contains("&"))
        #expect(!json.unicodeScalars.contains("\u{2028}"))
        #expect(json.contains("\"redirectTo\":null"))
        let decoded = try JSONDecoder().decode(RuleConfig.self, from: Data(json.utf8))
        #expect(decoded == config)
        let rule = CustomRule(host: "a.example", selector: "p", label: "l")
        let ruleCopy = try JSONDecoder().decode(CustomRule.self, from: JSONEncoder().encode(rule))
        #expect(ruleCopy == rule)
    }
}

struct FeatureCatalogTests {
    @Test func matchesSubdomains() {
        #expect(testCatalog.site(for: "m.youtube.com")?.id == "video")
        #expect(testCatalog.site(for: "notyoutube.com") == nil)
    }

    @Test func decodesWithMissingLists() throws {
        let json = #"{"version":1,"sites":[{"id":"s","name":"S","symbol":"x","hosts":["s.example"],"features":[{"id":"s.f","name":"F","detail":"d","defaultBanned":false}]}],"global":[]}"#
        let catalog = try JSONDecoder().decode(FeatureCatalog.self, from: Data(json.utf8))
        #expect(catalog.sites.first?.features.first?.hide.isEmpty == true)
    }

    @Test func bundledCatalogHasTheGlobalSwitches() {
        let ids = Set(FeatureCatalog.shared.global.map { $0.id })
        #expect(ids == ["global.autoplay", "global.infiniteScroll", "global.overlays"])
    }
}
