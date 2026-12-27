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
            WebContainer(webView: tab.readerView(for: article))
        }
        .background(Color(uiColor: .systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("readerPage")
    }
}
