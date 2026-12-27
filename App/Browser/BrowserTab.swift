import FoldCore
import Foundation
import Observation
import UIKit
import WebKit

struct PageError: Hashable {
    let message: String
    let url: URL?
}

struct PageBlock: Codable, Hashable, Sendable {
    let selector: String
    let label: String
    let text: String
}

@MainActor @Observable
final class BrowserTab: NSObject, Identifiable {
    /// What the web view holds while a block screen is up.
    private enum BlockSource {
        case none
        /// The navigation was stopped; the web view still has the page before it.
        case stopped
        /// The web view is on the blocked page itself.
        case showing
    }

    let id: UUID
    let isPrivate: Bool
    let webView: WKWebView

    private(set) var url: URL?
    var title: String = ""
    var isLoading: Bool = false
    var progress: Double = 0
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    private(set) var verdict: PageVerdict = .allow
    private(set) var error: PageError?
    private(set) var article: Article?
    var isReading: Bool = false
    private(set) var missingHighlights: Set<UUID> = []
    private(set) var isPicking: Bool = false

    let context: BrowserContext
    let throttler = PopupThrottler()
    @ObservationIgnored weak var owner: TabStore?
    let isPopup: Bool
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var blockSource: BlockSource = .none
    @ObservationIgnored private var pendingURL: URL?
    @ObservationIgnored private var attachedRules: WKContentRuleList?
    @ObservationIgnored private var lastCrash: Date?
    @ObservationIgnored private var pageTask: Task<Void, Never>?

    init(id: UUID, isPrivate: Bool, configuration: WKWebViewConfiguration,
         context: BrowserContext, isPopup: Bool) {
        // A popup's configuration arrives with the opener's scripts and handler; start clean.
        let controller = WKUserContentController()
        configuration.userContentController = controller
        self.id = id
        self.isPrivate = isPrivate
        self.context = context
        self.isPopup = isPopup
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        controller.add(WeakScriptHandler(tab: self), contentWorld: PageScripts.world, name: PageScripts.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isFindInteractionEnabled = true
        #if DEBUG
        webView.isInspectable = true
        #endif
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in self?.reload() }, for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        PageScripts.install(on: controller, config: context.features.config(for: nil))
        updateContentRules(reloadIfChanged: false)
        observe()
    }

    private func observe() {
        observations = [
            webView.observe(\.url) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.urlDidChange() }
            },
            webView.observe(\.title) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.titleDidChange() }
            },
            webView.observe(\.isLoading) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.loadingDidChange() }
            },
            webView.observe(\.estimatedProgress) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.progress = self?.webView.estimatedProgress ?? 0 }
            },
            webView.observe(\.canGoBack) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateHistoryState() }
            },
            webView.observe(\.canGoForward) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateHistoryState() }
            }
        ]
    }

    // MARK: Lifecycle

    /// Remembers a saved page; it loads the first time the tab is shown.
    func restore(url: URL, title: String) {
        pendingURL = url
        self.url = url
        self.title = title
    }

    func preparePopup(url: URL?) {
        self.url = url ?? URL(string: "about:blank")
    }

    func activate() {
        guard let pending = pendingURL else { return }
        load(pending)
    }

    func shutDown() {
        pageTask?.cancel()
        observations = []
        webView.stopLoading()
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.removeFromSuperview()
    }

    // MARK: Loading

    func load(_ url: URL) {
        pendingURL = nil
        clearBlock()
        self.url = url
        resetPageState()
        updateHistoryState()
        if AppModel.isDemo && url == Demo.sampleURL {
            webView.loadHTMLString(Demo.sampleHTML, baseURL: url)
        } else {
            webView.load(URLRequest(url: url))
        }
        context.onSessionChange()
    }

    func reload() {
        if let failed = error?.url {
            load(failed)
        } else if verdict != .allow {
            recheckVerdict()
        } else if let pending = pendingURL {
            load(pending)
        } else if AppModel.isDemo && url == Demo.sampleURL {
            load(Demo.sampleURL)
        } else {
            webView.reload()
        }
        endRefreshing()
    }

    func stop() {
        webView.stopLoading()
        endRefreshing()
    }

    func goBack() {
        if error != nil || blockSource == .stopped {
            returnToWebView()
        } else if webView.canGoBack {
            clearBlock()
            webView.goBack()
        } else {
            clearBlock()
            url = nil
            title = ""
        }
        updateHistoryState()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        clearBlock()
        webView.goForward()
    }

    /// Leaves an error or block screen for the page the web view still holds.
    private func returnToWebView() {
        clearBlock()
        error = nil
        url = webView.url
        title = webView.title ?? ""
    }

    private func clearBlock() {
        verdict = .allow
        blockSource = .none
    }

    private func resetPageState() {
        pageTask?.cancel()
        error = nil
        article = nil
        isReading = false
        isPicking = false
        missingHighlights = []
    }

    // MARK: Observation

    private func urlDidChange() {
        // A stopped or failed load makes WebKit fall back to the previous address; keep showing ours.
        if blockSource == .stopped || error != nil { return }
        guard let current = webView.url, current != url else { return }
        let previous = url.flatMap { PageKey($0) }
        url = current
        clearBlock()
        context.onSessionChange()
        // Same-document navigation to a different page (a jump to a fragment is not one).
        if !webView.isLoading && previous != PageKey(current) {
            resetPageState()
            if !enforceVerdict(current) {
                pageDidSettle(delay: 1.0)
            }
        }
        updateHistoryState()
    }

    private func titleDidChange() {
        if blockSource == .stopped || error != nil { return }
        let value = webView.title ?? ""
        if !value.isEmpty {
            title = value
            context.onSessionChange()
        }
    }

    private func loadingDidChange() {
        isLoading = webView.isLoading
        if !webView.isLoading { endRefreshing() }
    }

    private func updateHistoryState() {
        let covered = verdict != .allow || error != nil
        canGoBack = webView.canGoBack || covered
        canGoForward = webView.canGoForward
    }

    private func endRefreshing() {
        webView.scrollView.refreshControl?.endRefreshing()
    }

    // MARK: Blocking

    /// Applies the verdict for a page the web view is already on or heading to from a script.
    /// Returns true when the page was blocked or redirected.
    @discardableResult
    private func enforceVerdict(_ target: URL) -> Bool {
        let result = context.features.verdict(for: target)
        if result == .allow { return false }
        let showing = webView.url == target
        if let redirect = allowedRedirect(result) {
            if showing {
                fire("location.replace(target)", ["target": redirect.absoluteString])
            } else {
                load(redirect)
            }
            return true
        }
        block(result, url: target, source: showing ? .showing : .stopped)
        return true
    }

    private func allowedRedirect(_ result: PageVerdict) -> URL? {
        guard case let .featureBlocked(_, _, redirect) = result, let redirect,
              context.features.verdict(for: redirect) == .allow else { return nil }
        return redirect
    }

    private func block(_ result: PageVerdict, url blocked: URL, source: BlockSource) {
        resetPageState()
        verdict = result
        blockSource = source
        url = blocked
        title = ""
        webView.pauseAllMediaPlayback(completionHandler: nil)
        endRefreshing()
        updateHistoryState()
        context.onSessionChange()
    }

    private func recheckVerdict() {
        guard let current = url else { return }
        let result = context.features.verdict(for: current)
        if result == .allow {
            let source = blockSource
            clearBlock()
            if source == .stopped {
                load(current)
            } else {
                webView.reload()
                updateHistoryState()
            }
        } else {
            verdict = result
        }
    }

    // MARK: Rules

    func applyFeatureRules() {
        let target = webView.url ?? url
        let config = context.features.config(for: target)
        PageScripts.install(on: webView.configuration.userContentController, config: config)
        if pendingURL != nil { return }
        if verdict != .allow {
            updateContentRules(reloadIfChanged: false)
            recheckVerdict()
            return
        }
        if let current = url, error == nil, enforceVerdict(current) { return }
        setLiveRules(config)
        updateContentRules(reloadIfChanged: true)
    }

    private func setLiveRules(_ config: RuleConfig) {
        guard let data = config.json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        fire("Foldmark.rules.set(config)", ["config": object])
    }

    /// Attaches the ad-block list, or removes it while the site is paused.
    func updateContentRules(reloadIfChanged: Bool, for target: URL? = nil) {
        let host = SiteHost.of(target ?? webView.url ?? url)
        let paused = host.map { value in
            context.features.pausedHosts.contains { SiteHost.matches(value, $0) }
        } ?? false
        let wanted: WKContentRuleList? = paused ? nil : context.blocker.list
        guard wanted !== attachedRules else { return }
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()
        if let wanted { controller.add(wanted) }
        attachedRules = wanted
        if reloadIfChanged && webView.url != nil { reload() }
    }

    // MARK: JavaScript

    /// Runs a script whose result nobody needs.
    private func fire(_ body: String, _ arguments: [String: Any] = [:]) {
        Task { _ = await run(body, arguments) }
    }

    private func run(_ body: String, _ arguments: [String: Any] = [:]) async -> Any? {
        do {
            return try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil,
                                                         contentWorld: PageScripts.world)
        } catch {
            return nil
        }
    }

    func extractArticle() async -> Article? {
        let source = url
        guard verdict == .allow, error == nil else { return nil }
        let value = await run("return Foldmark.page.extract()")
        guard source == url, let found = PageScripts.decode(Article.self, from: value) else { return nil }
        article = found
        return found
    }

    func selectionAnchor() async -> TextAnchor? {
        let value = await run("return Foldmark.highlights.selectionAnchor()")
        guard let anchor = PageScripts.decode(TextAnchor.self, from: value), !anchor.exact.isEmpty else { return nil }
        return anchor
    }

    func pageOutline() async -> [PageBlock] {
        let value = await run("return Foldmark.page.outline()")
        return PageScripts.decode([PageBlock].self, from: value) ?? []
    }

    func scrollToHighlight(_ id: UUID) {
        isReading = false
        fire("Foldmark.highlights.scrollTo(id)", ["id": id.uuidString])
    }

    func startPicking() {
        guard verdict == .allow, error == nil, url != nil else { return }
        isReading = false
        isPicking = true
        fire("Foldmark.picker.start()")
    }

    func stopPicking() {
        isPicking = false
        fire("Foldmark.picker.stop()")
    }

    func refreshHighlights() {
        guard verdict == .allow, error == nil, pendingURL == nil, let current = url else { return }
        let found = PageKey(current).map { context.notes.notes(for: $0) } ?? []
        let items: [[String: Any]] = found.compactMap { note in
            guard let anchor = note.anchor else { return nil }
            let fields = ["exact": anchor.exact, "prefix": anchor.prefix, "suffix": anchor.suffix]
            return ["id": note.id.uuidString, "anchor": fields, "color": note.color.rawValue]
        }
        Task {
            let value = await run("return Foldmark.highlights.render(items)", ["items": items])
            guard current == url, let missing = value as? [String] else { return }
            missingHighlights = Set(missing.compactMap { UUID(uuidString: $0) })
        }
    }

    /// Reads the article and draws highlights once the page has had a moment to build itself.
    private func pageDidSettle(delay: Double) {
        pageTask?.cancel()
        pageTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            self?.refreshHighlights()
            _ = await self?.extractArticle()
            self?.recordVisit()
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            self?.refreshHighlights()
        }
    }

    private func recordVisit() {
        guard !isPrivate, verdict == .allow, error == nil, let current = url, SiteHost.of(current) != nil else { return }
        context.library.recordVisit(url: current, title: title.isEmpty ? (current.host ?? "") : title)
    }

    // MARK: Messages from foldmark.js

    func receive(type: String, body: [String: Any]) {
        switch type {
        case "pathBlocked":
            guard verdict == .allow, let path = body["path"] as? String,
                  let target = URL(string: path, relativeTo: webView.url)?.absoluteURL,
                  target.host == webView.url?.host else { return }
            enforceVerdict(target)
        case "urlChanged":
            guard let value = body["url"] as? String, let target = URL(string: value),
                  target.host == webView.url?.host, verdict == .allow else { return }
            enforceVerdict(target)
        case "highlightTapped":
            guard let value = body["id"] as? String, let noteID = UUID(uuidString: value) else { return }
            context.onHighlightTapped(noteID)
        case "elementPicked":
            guard isPicking, let selector = body["selector"] as? String, let label = body["label"] as? String,
                  !selector.isEmpty, selector.count < 1000, let host = SiteHost.of(webView.url) else { return }
            context.features.addRule(selector: selector, label: String(label.prefix(100)), host: host)
            stopPicking()
        case "pickerCancelled":
            isPicking = false
        default:
            break
        }
    }
}

// MARK: - Navigation

extension BrowserTab: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let target = navigationAction.request.url else { return .cancel }
        let scheme = target.scheme?.lowercased() ?? ""
        let isMain = navigationAction.targetFrame?.isMainFrame ?? false
        let tapped = navigationAction.navigationType == .linkActivated

        if scheme == "file" || scheme == "javascript" { return .cancel }
        if !["http", "https", "about", "data", "blob"].contains(scheme) {
            openExternally(target, userTapped: tapped && isMain)
            return .cancel
        }
        if scheme == "data" && isMain && !URLPolicy.allowsDataURL(target) { return .cancel }
        if navigationAction.shouldPerformDownload { return .download }
        guard isMain, scheme == "http" || scheme == "https" else { return .allow }

        let result = context.features.verdict(for: target)
        if result != .allow {
            if let redirect = allowedRedirect(result) {
                Task { [weak self] in self?.load(redirect) }
            } else {
                block(result, url: target, source: .stopped)
            }
            return .cancel
        }
        if verdict != .allow { clearBlock() }
        error = nil
        PageScripts.install(on: webView.configuration.userContentController,
                            config: context.features.config(for: target))
        updateContentRules(reloadIfChanged: false, for: target)
        return .allow
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().hasPrefix("attachment") {
            return .download
        }
        return navigationResponse.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        Downloads.shared.start(download)
        downloadStarted()
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        Downloads.shared.start(download)
        downloadStarted()
    }

    private func downloadStarted() {
        url = webView.url
        endRefreshing()
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        resetPageState()
        updateHistoryState()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let current = webView.url else { return }
        clearBlock()
        error = nil
        url = current
        title = webView.title ?? ""
        updateHistoryState()
        context.onSessionChange()
        if !enforceVerdict(current) {
            setLiveRules(context.features.config(for: current))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endRefreshing()
        if verdict == .allow { pageDidSettle(delay: 0.4) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        endRefreshing()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        endRefreshing()
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled { return }
        if failure.domain == "WebKitErrorDomain" && failure.code == 102 { return }
        if verdict != .allow { return }
        let failed = (failure.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? url
        self.error = PageError(message: failure.localizedDescription, url: failed)
        url = failed
        title = ""
        updateHistoryState()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let now = Date()
        if let lastCrash, now.timeIntervalSince(lastCrash) < 60 {
            resetPageState()
            error = PageError(message: "This page stopped working.", url: url)
            updateHistoryState()
        } else {
            lastCrash = now
            if let current = url, AppModel.isDemo && current == Demo.sampleURL {
                load(current)
            } else {
                webView.reload()
            }
        }
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        let methods = [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest,
                       NSURLAuthenticationMethodNTLM]
        guard methods.contains(space.authenticationMethod) else { return (.performDefaultHandling, nil) }
        guard challenge.previousFailureCount < 3, webView.window != nil,
              let login = await Dialogs.login(host: space.host, window: webView.window) else {
            return (.cancelAuthenticationChallenge, nil)
        }
        let credential = URLCredential(user: login.user, password: login.password, persistence: .forSession)
        return (.useCredential, credential)
    }
}
