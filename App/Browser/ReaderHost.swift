import FoldCore
import UIKit
import WebKit

/// The reader's web view, kept by the tab so its scroll position survives folding and panel changes.
/// JavaScript is off.
@MainActor
final class ReaderHost: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private let baseURL: URL?
    private let article: Article
    private let open: (URL) -> Void

    init(article: Article, baseURL: URL?, open: @escaping (URL) -> Void) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        self.baseURL = baseURL
        self.article = article
        self.open = open
        super.init()
        webView.navigationDelegate = self
        webView.loadHTMLString(ReaderDocument.html(for: article), baseURL: baseURL)
    }

    /// Whether what this view was built from is still what `other` would show.
    func shows(_ other: Article) -> Bool {
        other.html == article.html && other.title == article.title && other.byline == article.byline
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url else {
            return navigationAction.navigationType == .other ? .allow : .cancel
        }
        if url.fragment != nil, let baseURL, url.withoutFragment == baseURL.withoutFragment { return .allow }
        if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            open(url)
        }
        return .cancel
    }
}

extension URL {
    var withoutFragment: String {
        String(absoluteString.prefix { $0 != "#" })
    }

    /// The host as people should see it: the real one, without `www.`.
    var shownHost: String? {
        guard let host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    func sharesOrigin(with other: URL) -> Bool {
        guard let scheme = scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = host?.lowercased() else { return false }
        return scheme == other.scheme?.lowercased() && host == other.host?.lowercased() && port == other.port
    }
}
