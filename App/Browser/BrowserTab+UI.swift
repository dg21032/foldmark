import FoldCore
import UIKit
import WebKit

extension BrowserTab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let target = navigationAction.request.url
        guard let owner, URLPolicy.allowsPopup(target), throttler.take(.popupWindow) else { return nil }
        if let target, HostName.webHost(of: target) != nil, context.features.verdict(for: target) != .allow {
            // A blocked link opens a tab that shows the block screen instead of a live window.
            owner.newTab(url: target, isPrivate: isPrivate, select: true)
            return nil
        }
        return owner.newPopup(configuration: configuration, url: target, isPrivate: isPrivate).webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard isPopup else { return }
        owner?.close(id)
    }

    /// Opens another app, always asking first, and only for the tab being looked at.
    func openExternally(_ target: URL, from frame: WKFrameInfo) {
        guard owner?.selectedID == id, webView.window != nil, throttler.take(.externalScheme) else { return }
        let origin = frame.securityOrigin.host
        let site = origin.isEmpty ? "This page" : origin
        let scheme = target.scheme?.lowercased() ?? ""
        Task {
            let open = await Dialogs.confirm(title: "Open another app?",
                                             message: "\(site) wants to open a \(scheme) link.",
                                             action: "Open", window: webView.window)
            if open { await UIApplication.shared.open(target) }
        }
    }

    private func dialogTitle(_ frame: WKFrameInfo) -> String {
        let host = frame.securityOrigin.host
        return host.isEmpty ? "This page says" : "\(host) says"
    }

    private var canShowDialog: Bool {
        webView.window != nil && throttler.take(.alert)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        guard canShowDialog else { return }
        await Dialogs.alert(title: dialogTitle(frame), message: message, window: webView.window)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard canShowDialog else { return false }
        return await Dialogs.confirm(title: dialogTitle(frame), message: message, action: "OK",
                                     window: webView.window)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        guard canShowDialog else { return nil }
        return await Dialogs.prompt(title: dialogTitle(frame), message: prompt, initial: defaultText,
                                    window: webView.window)
    }
}
