import AppIntents
import Foundation
import SwiftUI
import FoldCore

private struct PageForSiriModifier: ViewModifier {
    let tab: BrowserTab

    static let activityType = "com.dg21032.foldmark.page"

    /// Only web pages in normal tabs that aren't blocked.
    private var pageURL: URL? {
        guard !tab.isPrivate, tab.verdict == .allow, let url = tab.url,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    func body(content: Content) -> some View {
        let url = pageURL
        let title = tab.title
        return content.userActivity(PageForSiriModifier.activityType, isActive: url != nil) { activity in
            guard let url else { return }
            activity.title = title
            activity.webpageURL = url
            activity.isEligibleForHandoff = false
            activity.appEntityIdentifier = EntityIdentifier(for: WebPageEntity.self, identifier: url.absoluteString)
        }
    }
}

extension View {
    /// Tells Siri which page is on screen.
    func pageForSiri(_ tab: BrowserTab) -> some View {
        modifier(PageForSiriModifier(tab: tab))
    }
}
