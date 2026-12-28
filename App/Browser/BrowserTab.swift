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
        /// Our address differs from the web view's on purpose: a stopped navigation, or the start page.
        case stopped
        /// The web view is on the blocked page itself.
        case showing
    }

    let id: UUID
    let isPrivate: Bool
    let webView: PageWebView

    private(set) var url: URL? {
        didSet {
            updateMediaSuspension()
        }
    }
    var title: String = ""
    var isLoading: Bool = false
    var progress: Double = 0
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    private(set) var verdict: PageVerdict = .allow {
        didSet { updateMediaSuspension() }
    }
    private(set) var error: PageError?
    /// Apple's Screen Time screen is over the page.
    private(set) var isBlockedByScreenTime = false
    private(set) var article: Article?
    var isReading: Bool = false
    private(set) var missingHighlights: Set<UUID> = []
    /// A highlight to go to as soon as it is on the page.
    @ObservationIgnored var pendingHighlight: UUID?
    private(set) var isPicking: Bool = false
    /// The address bar shrinks while reading down a page.
    var barCollapsed: Bool = false
    /// Find in page is open and needs the space of the address bar.
    var isFinding: Bool = false
    /// For the tab overview.
    private(set) var snapshot: UIImage?
    /// False from the start of a navigation until the page has stopped changing.
    private(set) var isSettled: Bool = false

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
    /// The address of the document on screen, as opposed to one still loading.
    @ObservationIgnored private var committedURL: URL?
    @ObservationIgnored private var redirects = RedirectLimiter()
    /// A navigation the app asked for is under way.
    @ObservationIgnored private var appNavigating = false
    /// The current navigation has a document on screen.
    @ObservationIgnored private var hasCommitted = false
    @ObservationIgnored private var replacing: (page: URL, since: Date)?
    @ObservationIgnored private var paidPages: Set<PageKey> = []
    @ObservationIgnored private var mediaSuspended = false
    @ObservationIgnored private var reader: ReaderHost?
    @ObservationIgnored private var textZoom: Double = 1
    @ObservationIgnored private var scrollAnchor: CGFloat = 0

    init(id: UUID, isPrivate: Bool, configuration: WKWebViewConfiguration,
         context: BrowserContext, isPopup: Bool) {
        // A popup's configuration arrives with the opener's scripts and handler; start clean.
        let controller = WKUserContentController()
        configuration.userContentController = controller
        self.id = id
        self.isPrivate = isPrivate
        self.context = context
        self.isPopup = isPopup
        self.webView = PageWebView(frame: .zero, configuration: configuration)
        super.init()

        controller.add(WeakScriptHandler(tab: self), contentWorld: PageScripts.world, name: PageScripts.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isFindInteractionEnabled = true
        webView.onSelection = { [weak self] action in
            guard let self else { return }
            Task { await AppModel.shared.handleSelection(action, in: self) }
        }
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
            },
            webView.scrollView.observe(\.contentOffset) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.pageDidScroll() }
            }
        ]
    }

    /// Collapses the bar after a deliberate scroll down and brings it back on the way up.
    private func pageDidScroll() {
        let view = webView.scrollView
        let y = view.contentOffset.y + view.adjustedContentInset.top
        let end = view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom
        if y <= 8 {
            scrollAnchor = 0
            if barCollapsed { barCollapsed = false }
            return
        }
        guard view.isTracking || view.isDecelerating, y < end - 8 else { return }
        if barCollapsed ? y > scrollAnchor : y < scrollAnchor {
            scrollAnchor = y // still going the same way
        } else if abs(y - scrollAnchor) > 40 {
            barCollapsed.toggle()
            scrollAnchor = y
        }
    }

    /// The keyboard is up for a field on the page.
    var isTypingOnPage: Bool {
        webView.scrollView.subviews.contains { $0.isFirstResponder }
    }

    func updateFinding() {
        let visible = webView.findInteraction?.isFindNavigatorVisible ?? false
        if visible != isFinding { isFinding = visible }
    }

    func applyZoom() {
        // Resizes the words and lets the page wrap again. WebKit's own page zoom pushes them off the edge.
        let wanted = Look.shared.zoom(for: url)
        guard wanted != 1 || textZoom != 1 else { return }
        textZoom = wanted
        fire("""
            const root = document.documentElement;
            if (!root) return;
            if (size === 100) root.style.removeProperty('-webkit-text-size-adjust');
            else root.style.setProperty('-webkit-text-size-adjust', size + '%', 'important');
            """, ["size": Int((wanted * 100).rounded())])
    }

    func updateSnapshot() {
        let size = webView.bounds.size
        guard url != nil, !isCovered, !isBlockedByScreenTime, webView.window != nil, size.width > 0, size.height > 0 else { return }
        let scale = min(1, 400 / size.width)
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        // Drawn at once, before another screen covers the page.
        snapshot = UIGraphicsImageRenderer(size: target).image { _ in
            webView.drawHierarchy(in: CGRect(origin: .zero, size: target), afterScreenUpdates: false)
        }
    }

    // MARK: Lifecycle

    /// Remembers a saved page; it loads the first time the tab is shown.
    func restore(url: URL, title: String) {
        pendingURL = url
        self.url = url
        self.title = title
    }

    /// A new window shows about:blank until a document commits: the opener may still be filling it,
    /// so the address it was asked to load proves nothing.
    func preparePopup() {
        url = URL(string: "about:blank")
    }

    func activate() {
        guard let pending = pendingURL else { return }
        load(pending)
    }

    func shutDown() {
        pageTask?.cancel()
        observations = []
        reader = nil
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
        // A jump within the current document loads nothing new.
        let jump = url.fragment != nil && verdict == .allow && error == nil
            && committedURL?.withoutFragment == url.withoutFragment
        clearBlock()
        self.url = url
        if !jump { resetPageState() }
        updateHistoryState()
        appNavigating = true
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
        } else if url != nil {
            appNavigating = true
            webView.reload()
        }
        endRefreshing()
    }

    func stop() {
        webView.stopLoading()
        endRefreshing()
    }

    /// Goes back, stepping over pages that are blocked now.
    func goBack() {
        if error != nil || blockSource == .stopped,
           let held = webView.url, held != error?.url, context.features.verdict(for: held) == .allow {
            returnToWebView()
        } else {
            goToAllowed(in: webView.backForwardList.backList)
        }
        updateHistoryState()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        if blockSource != .showing { clearBlock() }
        error = nil
        appNavigating = true
        webView.goForward()
    }

    /// Goes to the newest entry that isn't blocked, or else to the start page.
    private func goToAllowed(in items: [WKBackForwardListItem]) {
        guard let item = items.last(where: { context.features.verdict(for: $0.url) == .allow }) else {
            showStartPage()
            return
        }
        // While the web view is on a blocked page, stay covered until the older one arrives.
        if blockSource != .showing { clearBlock() }
        error = nil
        appNavigating = true
        webView.go(to: item)
    }

    private func showStartPage() {
        resetPageState()
        verdict = .allow
        blockSource = .stopped
        appNavigating = false
        url = nil
        title = ""
        webView.stopLoading()
        updateHistoryState()
        context.onSessionChange()
    }

    /// Leaves an error or block screen for the page the web view still holds.
    private func returnToWebView() {
        clearBlock()
        error = nil
        url = webView.url
        committedURL = webView.url
        title = webView.title ?? ""
        hasCommitted = true
        pageDidSettle()
    }

    private func clearBlock() {
        verdict = .allow
        blockSource = .none
    }

    private func resetPageState() {
        pageTask?.cancel()
        pageTask = nil
        isSettled = false
        hasCommitted = false
        error = nil
        article = nil
        reader = nil
        isReading = false
        isPicking = false
        missingHighlights = []
        snapshot = nil
        isFinding = false
        barCollapsed = false
        scrollAnchor = 0
    }

    /// The start page, a block screen or an error is in front of the web view.
    var isCovered: Bool {
        blockSource == .stopped || verdict != .allow || error != nil
    }

    /// The reader view, kept until the article changes.
    func readerView(for article: Article) -> WKWebView {
        if let reader, reader.shows(article) { return reader.webView }
        let host = ReaderHost(article: article, baseURL: url) { [weak self] target in
            self?.isReading = false
            self?.load(target)
        }
        reader = host
        return host.webView
    }

    /// Activates a restored tab and waits until its page has settled. At the deadline, a document
    /// that is on screen counts as ready: hanging images or long polls must not rule it out.
    func waitUntilReady(timeout: Duration) async -> Bool {
        activate()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if verdict != .allow || error != nil || url == nil { return false }
            if isSettled && pendingURL == nil { return true }
            if Task.isCancelled { return false }
            if clock.now >= deadline { return hasCommitted && pendingURL == nil }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    // MARK: Observation

    /// WebKit also reports addresses that are only loading. A page could use that to show
    /// another site's address over its own content, so only the committed origin is accepted here.
    private func urlDidChange() {
        // A stopped or failed load makes WebKit fall back to the previous address; keep showing ours.
        // A covered page can't bring itself back with pushState either.
        if isCovered && !(appNavigating && verdict != .allow) { return }
        guard let current = webView.url, current != url,
              let committed = committedURL, current.sharesOrigin(with: committed) else { return }
        let previous = url
        url = current
        context.onSessionChange()
        if !webView.isLoading {
            committedURL = current
            if current != replacing?.page { replacing = nil }
            appNavigating = false
            redirects.committed()
            sameDocumentChange(from: previous, to: current)
        }
        updateHistoryState()
    }

    private func sameDocumentChange(from previous: URL?, to current: URL) {
        // A jump to a fragment is not another page.
        if previous.flatMap({ PageKey($0) }) == PageKey(current) { return }
        clearBlock()
        resetPageState()
        hasCommitted = true
        let wentBack = previous != nil && webView.backForwardList.forwardList.first?.url == previous
        let result = context.features.verdict(for: current)
        if wentBack && result != .allow {
            block(result, url: current, source: .showing)
            goToAllowed(in: webView.backForwardList.backList)
        } else if !enforceVerdict(current) {
            pageDidSettle()
        }
    }

    /// Once loading has ended, the web view's address is the document on screen.
    private func syncAddress() {
        guard !isCovered, pendingURL == nil, !webView.isLoading, !isPopup || committedURL != nil,
              let current = webView.url else { return }
        if current != url {
            url = current
            title = webView.title ?? ""
            context.onSessionChange()
        }
        committedURL = current
        hasCommitted = true
        updateHistoryState()
        if !isSettled && pageTask == nil && verdict == .allow {
            pageDidSettle()
        }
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
        if !webView.isLoading {
            endRefreshing()
            syncAddress()
        }
    }

    private func updateHistoryState() {
        let covered = verdict != .allow || error != nil
        canGoBack = url != nil && (webView.canGoBack || covered)
        canGoForward = url != nil && webView.canGoForward
    }

    /// Nothing plays behind the start page or a block screen.
    private func updateMediaSuspension() {
        let suspended = url == nil || verdict != .allow || isBlockedByScreenTime
        guard suspended != mediaSuspended else { return }
        mediaSuspended = suspended
        webView.setAllMediaPlaybackSuspended(suspended, completionHandler: nil)
    }

    func setBlockedByScreenTime(_ blocked: Bool) {
        guard blocked != isBlockedByScreenTime else { return }
        isBlockedByScreenTime = blocked
        if blocked {
            isReading = false
            article = nil
            snapshot = nil
        } else if isSettled {
            Task { _ = await extractArticle() }
        }
        updateMediaSuspension()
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
        // The address change and the script both report one navigation; replace the page once.
        if showing, let replacing, replacing.page == target, Date().timeIntervalSince(replacing.since) < 2 {
            return true
        }
        if let redirect = allowedRedirect(result, from: target) {
            if showing {
                replacing = (page: target, since: Date())
                fire("location.replace(target)", ["target": redirect.absoluteString])
            } else {
                load(redirect)
            }
            return true
        }
        block(result, url: target, source: showing ? .showing : .stopped)
        return true
    }

    /// The redirect to follow, or nil when this would be a loop.
    private func allowedRedirect(_ result: PageVerdict, from source: URL) -> URL? {
        guard case let .featureBlocked(_, _, redirect) = result, let redirect,
              context.features.verdict(for: redirect) == .allow,
              redirects.allows(from: source, to: redirect, at: Date()) else { return nil }
        return redirect
    }

    private func block(_ result: PageVerdict, url blocked: URL, source: BlockSource) {
        resetPageState()
        verdict = result
        blockSource = source
        appNavigating = false
        url = blocked
        title = ""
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
                appNavigating = true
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
        let config = ruleConfig(for: target)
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

    private func isPaid(_ target: URL?) -> Bool {
        guard let key = target.flatMap({ PageKey($0) }) else { return false }
        return paidPages.contains(key)
    }

    private func ruleConfig(for target: URL?) -> RuleConfig {
        context.features.config(for: target, isPaid: isPaid(target), isPrivate: isPrivate)
    }

    private func scriptObject(_ config: RuleConfig) -> Any? {
        guard let data = config.json.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func setLiveRules(_ config: RuleConfig) {
        guard let object = scriptObject(config) else { return }
        fire("Foldmark.rules.set(config)", ["config": object])
    }

    /// Attaches the ad-block list, or removes it while the site is paused.
    func updateContentRules(reloadIfChanged: Bool, for target: URL? = nil) {
        let host = (target ?? webView.url ?? url).flatMap { HostName.webHost(of: $0) }
        let paused = host.map { value in
            context.features.pausedHosts.contains { HostName.matches(value, domain: $0) }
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
        guard verdict == .allow, error == nil, !isBlockedByScreenTime,
              let current = url, let key = PageKey(current) else { return nil }
        // The person's own hide rules could hide a paywall from the check, so they come off while
        // the page is read and go back only if it isn't paid. One script call, so nothing flashes.
        let bare = context.features.config(for: current, isPaid: true, isPrivate: isPrivate)
        let full = context.features.config(for: current, isPrivate: isPrivate)
        let value: Any?
        if bare != full, let bareObject = scriptObject(bare), let fullObject = scriptObject(full) {
            value = await run("""
                Foldmark.rules.set(bare);
                const article = Foldmark.page.extract();
                if (article.access !== "paid") Foldmark.rules.set(full);
                return article;
                """, ["bare": bareObject, "full": fullObject])
        } else {
            value = await run("return Foldmark.page.extract()")
        }
        guard let found = PageScripts.decode(Article.self, from: value),
              url.flatMap({ PageKey($0) }) == key,
              URL(string: found.url).flatMap({ PageKey($0) }) == key else { return nil }
        if found.access == .paid {
            paidPages.insert(key)
        } else {
            paidPages.remove(key)
        }
        PageScripts.install(on: webView.configuration.userContentController, config: ruleConfig(for: current))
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

    /// Not offered on paid articles.
    func startPicking() {
        guard verdict == .allow, error == nil, url != nil, !isPaid(url) else { return }
        isReading = false
        isPicking = true
        Task {
            if article == nil { _ = await extractArticle() }
            guard isPicking else { return }
            if isPaid(url) {
                isPicking = false
            } else {
                fire("Foldmark.picker.start()")
            }
        }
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
            let value = await run("""
                const missing = Foldmark.highlights.render(items);
                return { missing, places: Foldmark.highlights.places(), topics: hasNotes ? Foldmark.page.topics() : null };
                """, ["items": items, "hasNotes": !found.isEmpty])
            guard current == url, let result = value as? [String: Any], let missing = result["missing"] as? [String] else { return }
            missingHighlights = Set(missing.compactMap { UUID(uuidString: $0) })
            let places = (result["places"] as? [[String: Any]] ?? []).compactMap { place -> (id: UUID, heading: String?)? in
                guard let id = (place["id"] as? String).flatMap({ UUID(uuidString: $0) }) else { return nil }
                return (id: id, heading: place["heading"] as? String)
            }
            context.notes.setPlaces(places)
            if let key = PageKey(current), let topics = PageScripts.decode(PageTopics.self, from: result["topics"]) {
                context.notes.setTopics(topics, for: key)
            }
            if let wanted = pendingHighlight, places.contains(where: { $0.id == wanted }) {
                pendingHighlight = nil
                scrollToHighlight(wanted)
            }
        }
    }

    /// Waits for the page to stop changing, then reads the article and draws highlights.
    private func pageDidSettle() {
        pageTask?.cancel()
        pageTask = Task { [weak self] in
            await self?.waitForQuiet()
            if Task.isCancelled { return }
            self?.refreshHighlights()
            _ = await self?.extractArticle()
            if Task.isCancelled { return }
            self?.isSettled = true
            self?.recordVisit()
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            self?.refreshHighlights()
        }
    }

    /// The DOM is ready and has been still for one second, or six seconds have passed.
    private func waitForQuiet() async {
        let value = await run("""
            return await new Promise((resolve) => {
              let timer, observer;
              const done = () => {
                if (observer) observer.disconnect();
                clearTimeout(timer);
                clearTimeout(cap);
                resolve(true);
              };
              const cap = setTimeout(done, 6000);
              const watch = () => {
                observer = new MutationObserver(() => { clearTimeout(timer); timer = setTimeout(done, 1000); });
                observer.observe(document, { subtree: true, childList: true, characterData: true });
                timer = setTimeout(done, 1000);
              };
              if (document.readyState === "loading") {
                document.addEventListener("DOMContentLoaded", watch, { once: true });
              } else {
                watch();
              }
            });
            """)
        if value == nil {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private func recordVisit() {
        guard !isPrivate, verdict == .allow, error == nil, let current = url,
              HostName.webHost(of: current) != nil else { return }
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
                  !selector.isEmpty, selector.count < 1000, !isPaid(webView.url),
                  let host = webView.url?.shownHost else { return }
            if isPrivate {
                context.features.addTemporaryRule(selector: selector, label: String(label.prefix(100)), host: host)
            } else {
                context.features.addRule(selector: selector, label: String(label.prefix(100)), host: host)
            }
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
        // A page behind the start page or a block screen doesn't get to navigate by itself.
        if isMain && isCovered && !appNavigating { return .cancel }

        if scheme == "file" || scheme == "javascript" { return .cancel }
        if !["http", "https", "about", "data", "blob"].contains(scheme) {
            openExternally(target, from: navigationAction.sourceFrame)
            return .cancel
        }
        if scheme == "data" && isMain && !URLPolicy.allowsDataURL(target) { return .cancel }
        if navigationAction.shouldPerformDownload { return .download }
        guard isMain, scheme == "http" || scheme == "https" else { return .allow }

        let result = context.features.verdict(for: target)
        if result != .allow {
            if navigationAction.navigationType == .backForward && skipBack(past: target) { return .cancel }
            if let redirect = allowedRedirect(result, from: target) {
                Task { [weak self] in self?.load(redirect) }
            } else {
                block(result, url: target, source: .stopped)
            }
            return .cancel
        }
        // A block screen stays up until the next page commits.
        if blockSource == .stopped { clearBlock() }
        error = nil
        PageScripts.install(on: webView.configuration.userContentController, config: ruleConfig(for: target))
        updateContentRules(reloadIfChanged: false, for: target)
        return .allow
    }

    /// A back swipe onto a blocked entry carries on to the one before it.
    private func skipBack(past target: URL) -> Bool {
        let list = webView.backForwardList
        var earlier = list.backList
        if let index = earlier.lastIndex(where: { $0.url == target }) {
            earlier = Array(earlier[..<index])
        } else if list.currentItem?.url != target {
            return false
        }
        Task { [weak self] in
            self?.goToAllowed(in: earlier)
            self?.updateHistoryState()
        }
        return true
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
        endRefreshing()
        syncAddress()
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        resetPageState()
        updateHistoryState()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let current = webView.url else { return }
        clearBlock()
        error = nil
        replacing = nil
        appNavigating = false
        hasCommitted = true
        redirects.committed()
        committedURL = current
        url = current
        title = webView.title ?? ""
        applyZoom()
        updateHistoryState()
        context.onSessionChange()
        if !enforceVerdict(current) {
            setLiveRules(ruleConfig(for: current))
            // Don't wait for every image: the DOM going quiet is enough.
            pageDidSettle()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endRefreshing()
        if verdict == .allow { pageDidSettle() }
        if !isPrivate && verdict == .allow { SiteIcons.shared.capture(from: webView) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        appNavigating = false
        endRefreshing()
        syncAddress()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        endRefreshing()
        let failure = error as NSError
        let cancelled = failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled
        if cancelled || (failure.domain == "WebKitErrorDomain" && failure.code == 102) {
            syncAddress()
            return
        }
        appNavigating = false
        if verdict != .allow { return }
        let failed = (failure.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? url
        // WebKit's codes for a page stopped by the web content settings.
        let restricted = failure.domain == "WebKitErrorDomain" && (failure.code == 104 || failure.code == 105)
        self.error = PageError(message: restricted ? "This site is restricted in Screen Time." : failure.localizedDescription,
                               url: failed)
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
                appNavigating = true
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
