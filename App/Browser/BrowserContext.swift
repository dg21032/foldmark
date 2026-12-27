import FoldCore
import Foundation

/// What a tab needs from the app. Tabs never reach for `AppModel.shared`, which is still being built when they start.
@MainActor
final class BrowserContext {
    let notes: NoteStore
    let features: FeatureStore
    let library: LibraryStore
    let blocker = ContentBlocker()
    var onSessionChange: @MainActor () -> Void = {}
    var onHighlightTapped: @MainActor (UUID) -> Void = { _ in }

    init(notes: NoteStore, features: FeatureStore, library: LibraryStore) {
        self.notes = notes
        self.features = features
        self.library = library
    }
}

/// Host names as the feature store keys them. Mirrors FoldCore's normalisation.
enum SiteHost {
    static func of(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard var host = url.host?.lowercased() else { return nil }
        while host.hasSuffix(".") { host.removeLast() }
        var stripped = true
        while stripped {
            stripped = false
            for prefix in ["www.", "m.", "mobile.", "amp."] where host.hasPrefix(prefix) {
                let rest = String(host.dropFirst(prefix.count))
                if rest.contains(".") {
                    host = rest
                    stripped = true
                    break
                }
            }
        }
        if host == "twitter.com" { return "x.com" }
        if host.hasSuffix(".twitter.com") { return String(host.dropLast("twitter.com".count)) + "x.com" }
        return host.isEmpty ? nil : host
    }

    static func matches(_ host: String, _ rule: String) -> Bool {
        host == rule || host.hasSuffix("." + rule)
    }
}
