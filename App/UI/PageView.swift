import FoldCore
import SwiftUI
import WebKit

/// The current tab: start page, page, reader, block screen or error.
struct PageView: View {
    let tab: BrowserTab

    var body: some View {
        layers
            .overlay(alignment: .top) { LoadingLine(tab: tab) }
            .safeAreaInset(edge: .bottom) {
                if tab.isPicking { PickerBar(tab: tab) }
            }
            .pageForSiri(tab)
    }

    @ViewBuilder private var layers: some View {
        if tab.verdict != .allow {
            BlockedView(tab: tab)
        } else if let error = tab.error {
            ErrorView(tab: tab, error: error)
        } else if tab.url == nil {
            StartPage(tab: tab)
        } else {
            ZStack {
                WebContainer(webView: tab.webView)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .accessibilityHidden(tab.isReading)
                if tab.isReading, let article = tab.article {
                    ReaderPage(tab: tab, article: article)
                }
            }
        }
    }
}

private struct LoadingLine: View {
    let tab: BrowserTab

    var body: some View {
        if tab.isLoading {
            ProgressView(value: min(max(tab.progress, 0), 1))
                .progressViewStyle(.linear)
                .accessibilityLabel("Loading")
        }
    }
}

private struct PickerBar: View {
    let tab: BrowserTab

    var body: some View {
        HStack {
            Text("Tap something on the page to hide it.")
            Spacer()
            Button("Cancel") { tab.stopPicking() }
        }
        .font(.subheadline)
        .padding()
        .background(.bar)
    }
}

private struct ErrorView: View {
    let tab: BrowserTab
    let error: PageError

    var body: some View {
        ContentUnavailableView {
            Label("Page not loaded", systemImage: "wifi.exclamationmark")
        } description: {
            Text(error.message)
        } actions: {
            Button("Try again") { tab.reload() }
                .buttonStyle(.borderedProminent)
            Button("Go back") { tab.goBack() }
        }
    }
}

private struct ReaderPage: View {
    let tab: BrowserTab
    let article: Article

    var body: some View {
        VStack(spacing: 0) {
            if article.access == .paid {
                Text("Only the visible part of this article is shown.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
            ReaderWebView(html: ReaderDocument.html(for: article), baseURL: tab.url) { url in
                tab.isReading = false
                tab.load(url)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("readerPage")
    }
}

/// A separate web view with JavaScript off.
private struct ReaderWebView: UIViewRepresentable {
    let html: String
    let baseURL: URL?
    let open: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.open = open
        context.coordinator.baseURL = baseURL
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        uiView.loadHTMLString(html, baseURL: baseURL)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var html: String?
        var baseURL: URL?
        var open: (URL) -> Void = { _ in }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                return navigationAction.navigationType == .other ? .allow : .cancel
            }
            if url.fragment != nil && withoutFragment(url) == baseURL.map(withoutFragment) { return .allow }
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                open(url)
            }
            return .cancel
        }

        private func withoutFragment(_ url: URL) -> String {
            String(url.absoluteString.prefix { $0 != "#" })
        }
    }
}
