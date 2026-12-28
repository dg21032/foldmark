import SwiftUI
import UIKit
import WebKit

/// Shows a tab's web view. The web view belongs to the tab and moves between containers,
/// for example when the phone opens or closes.
struct WebContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WebHostView {
        let view = WebHostView()
        view.show(webView)
        return view
    }

    func updateUIView(_ uiView: WebHostView, context: Context) {
        uiView.show(webView)
    }

    static func dismantleUIView(_ uiView: WebHostView, coordinator: ()) {
        uiView.release()
    }
}

final class WebHostView: UIView {
    private var webView: WKWebView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = Paper.radius
        layer.cornerCurve = .continuous
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        clipsToBounds = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ next: WKWebView) {
        if let old = webView, old !== next, old.superview === self {
            old.removeFromSuperview()
        }
        webView = next
        attach()
    }

    func release() {
        if let webView, webView.superview === self {
            webView.removeFromSuperview()
        }
        webView = nil
    }

    private func attach() {
        guard let webView, webView.superview !== self else { return }
        // A container that is off screen must not take the web view from one that is on screen.
        if window == nil && webView.superview?.window != nil { return }
        webView.frame = bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(webView)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { attach() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if window != nil { attach() }
        if let webView, webView.superview === self { webView.frame = bounds }
    }
}
