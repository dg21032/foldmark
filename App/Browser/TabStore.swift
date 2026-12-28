import FoldCore
import Foundation
import Observation
import WebKit

@MainActor @Observable
final class TabStore {
    private(set) var tabs: [BrowserTab] = []
    var selectedID: UUID = UUID() {
        didSet {
            if oldValue != selectedID {
                // The old page is still on screen at this point, so its preview can be taken now.
                tabs.first { $0.id == oldValue }?.updateSnapshot()
                context.onTabChange()
            }
            selected.activate()
            context.onSessionChange()
        }
    }

    var selected: BrowserTab {
        tabs.first { $0.id == selectedID } ?? tabs[0]
    }

    let context: BrowserContext
    @ObservationIgnored private var privateData: WKWebsiteDataStore?
    @ObservationIgnored private var closed: [URL] = []

    init(context: BrowserContext, session: TabSession?) {
        self.context = context
        var restored: [BrowserTab] = []
        var seen = Set<UUID>()
        for saved in session?.tabs ?? [] {
            guard !seen.contains(saved.id) else { continue }
            seen.insert(saved.id)
            let tab = makeTab(id: saved.id, isPrivate: false)
            tab.restore(url: saved.url, title: saved.title)
            restored.append(tab)
        }
        if restored.isEmpty {
            restored = [makeTab(id: UUID(), isPrivate: false)]
        }
        tabs = restored
        let wanted = session?.selected
        selectedID = restored.first { $0.id == wanted }?.id ?? restored[0].id
        selected.activate()
        context.blocker.onReady = { [weak self] in
            self?.tabs.forEach { $0.updateContentRules(reloadIfChanged: false) }
        }
    }

    /// What is saved on disk. Private tabs are never part of it.
    var session: TabSession {
        let saved: [SavedTab] = tabs.compactMap { tab in
            guard !tab.isPrivate, let url = tab.url, HostName.webHost(of: url) != nil else { return nil }
            return SavedTab(id: tab.id, url: url, title: tab.title)
        }
        let current = selected.isPrivate ? nil : selectedID
        return TabSession(tabs: saved, selected: current)
    }

    @discardableResult
    func newTab(url: URL?, isPrivate: Bool, select: Bool) -> BrowserTab {
        let tab = makeTab(id: UUID(), isPrivate: isPrivate)
        tabs.append(tab)
        if let url { tab.load(url) }
        if select { selectedID = tab.id }
        context.onSessionChange()
        return tab
    }

    /// A window opened by a page. WebKit loads the request itself.
    func newPopup(configuration: WKWebViewConfiguration, isPrivate: Bool) -> BrowserTab {
        let tab = BrowserTab(id: UUID(), isPrivate: isPrivate, configuration: configuration,
                             context: context, isPopup: true)
        tab.owner = self
        tab.preparePopup()
        tabs.append(tab)
        selectedID = tab.id
        return tab
    }

    func close(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[index]
        if !tab.isPrivate, let url = tab.url, HostName.webHost(of: url) != nil {
            closed.append(url)
            if closed.count > 20 { closed.removeFirst() }
        }
        let wasSelected = tab.id == selectedID
        // The next tab comes from the same side: closing a normal tab never opens a private one.
        let group = tabs.filter { $0.isPrivate == tab.isPrivate }
        let place = group.firstIndex { $0.id == id } ?? 0
        var rest = group.filter { $0.id != id }
        if rest.isEmpty && (!tab.isPrivate || !tabs.contains { !$0.isPrivate }) {
            let blank = makeTab(id: UUID(), isPrivate: false)
            tabs.append(blank)
            rest = [blank]
        }
        if rest.isEmpty { rest = tabs.filter { !$0.isPrivate } }
        if wasSelected { selectedID = rest[min(place, rest.count - 1)].id }
        tabs.removeAll { $0.id == id }
        tab.shutDown()
        if !tabs.contains(where: { $0.isPrivate }) {
            privateData = nil
            context.features.clearTemporaryRules()
        }
        context.onSessionChange()
    }

    func select(_ id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    /// Swiping the address bar. Past the last tab there is a new one, as in Safari.
    func selectNeighbour(forward: Bool) {
        let group = tabs.filter { $0.isPrivate == selected.isPrivate }
        guard let index = group.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = index + (forward ? 1 : -1)
        if group.indices.contains(next) {
            selectedID = group[next].id
        } else if forward && selected.url != nil {
            newTab(url: nil, isPrivate: selected.isPrivate, select: true)
        }
    }

    func reopenLast() {
        guard let url = closed.popLast() else { return }
        newTab(url: url, isPrivate: false, select: true)
    }

    private func makeTab(id: UUID, isPrivate: Bool) -> BrowserTab {
        let configuration = WKWebViewConfiguration()
        if isPrivate {
            let store = privateData ?? WKWebsiteDataStore.nonPersistent()
            privateData = store
            configuration.websiteDataStore = store
        } else {
            configuration.websiteDataStore = WKWebsiteDataStore.default()
        }
        configuration.allowsInlineMediaPlayback = true
        // Autoplay is stopped by the page script, which follows the switch in open tabs too.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let tab = BrowserTab(id: id, isPrivate: isPrivate, configuration: configuration,
                             context: context, isPopup: false)
        tab.owner = self
        return tab
    }
}
