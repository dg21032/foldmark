import Foundation
import Observation
import WebKit

/// Compiles the bundled ad-block list once per app version. Browsing works without it.
@MainActor @Observable
final class ContentBlocker {
    private(set) var failure: String?
    @ObservationIgnored private(set) var list: WKContentRuleList?
    @ObservationIgnored var onReady: @MainActor () -> Void = {}
    @ObservationIgnored private var started = false

    private var identifier: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "foldmark-adblock-\(version)-\(build)"
    }

    func start() {
        guard !started else { return }
        started = true
        guard let store = WKContentRuleListStore.default() else {
            failure = "Ad blocking is not available."
            return
        }
        let identifier = identifier
        Task {
            if let found = try? await store.contentRuleList(forIdentifier: identifier) {
                finish(found)
            } else {
                await compile()
            }
        }
    }

    private func compile() async {
        let json: String? = await Task.detached(priority: .utility) { () -> String? in
            guard let url = Bundle.main.url(forResource: "ad-block", withExtension: "json") else { return nil }
            return try? String(contentsOf: url, encoding: .utf8)
        }.value
        guard let json, let store = WKContentRuleListStore.default() else {
            failure = "The ad block list could not be read."
            return
        }
        if let compiled = try? await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) {
            finish(compiled)
        } else {
            failure = "The ad block list could not be compiled."
        }
    }

    private func finish(_ compiled: WKContentRuleList) {
        list = compiled
        onReady()
    }
}
