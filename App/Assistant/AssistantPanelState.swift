import Foundation
import Observation
import SwiftUI
import FoldCore

enum AssistantMode: String, CaseIterable, Identifiable, Sendable {
    case summary, ask, framing, keyPoints, cleanUp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .summary: return "Summary"
        case .ask: return "Ask"
        case .framing: return "Bias check"
        case .keyPoints: return "Key points"
        case .cleanUp: return "Clean up"
        }
    }
}

/// Everything made for one page this session. Nothing here is written to disk.
struct PageResults {
    var url: URL
    var title: String
    var paid = false
    /// Tells a changed page from the one the results were made from.
    var fingerprint = 0
    /// Set for private tabs: the results go when the tab does.
    var privateTab: UUID?
    var summaries: [SummaryStyle: String] = [:]
    var exchanges: [Exchange] = []
    var framing: BiasReport?
    var hideChoices: [PageBlock]?
    /// Highlights the key points request just added, so they can be taken back together.
    var added: [UUID] = []

    init(url: URL, title: String) {
        self.url = url
        self.title = title
    }
}

@MainActor @Observable
final class AssistantPanelState {
    struct Running: Equatable {
        var id: Int
        var key: String
        var mode: AssistantMode
        var style: SummaryStyle
        var question: String
        var partial: String
    }

    var style: SummaryStyle = .brief
    var pages: [String: PageResults] = [:]
    private(set) var running: Running?
    private(set) var failure: (key: String, mode: AssistantMode, message: String)?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var watchingTabs = false

    func start(key: String, mode: AssistantMode, question: String = "",
               work: @escaping @MainActor (Int) async throws -> Void) {
        stop()
        runID += 1
        let id = runID
        failure = nil
        running = Running(id: id, key: key, mode: mode, style: style, question: question, partial: "")
        task = Task { @MainActor in
            do {
                try await work(id)
                if id == self.runID && !Task.isCancelled {
                    self.announce(mode == .ask ? "Answer ready" : mode.title + " ready")
                }
            } catch is CancellationError {
                // Stopped or replaced.
            } catch {
                if id == self.runID && !Task.isCancelled {
                    let message = PageAssistant.message(for: error)
                    self.failure = (key: key, mode: mode, message: message)
                    self.announce(message)
                }
            }
            if id == self.runID { self.running = nil }
        }
    }

    func update(_ id: Int, partial: String) {
        if running?.id == id { running?.partial = partial }
    }

    func save(key: String, tab: BrowserTab, url: URL, article: Article, change: (inout PageResults) -> Void) {
        if tab.isPrivate {
            // Closed while the request ran.
            guard AppModel.shared.tabs.tabs.contains(where: { $0.id == tab.id }) else { return }
            watchTabs()
        }
        var page = pages[key] ?? PageResults(url: url, title: article.title)
        page.url = url
        page.title = article.title
        page.paid = article.access == .paid
        page.fingerprint = article.text.hashValue
        page.privateTab = tab.isPrivate ? tab.id : nil
        change(&page)
        pages[key] = page
    }

    private func watchTabs() {
        if watchingTabs { return }
        watchingTabs = true
        withObservationTracking {
            _ = AppModel.shared.tabs.tabs.map { $0.id }
        } onChange: {
            Task { @MainActor in
                self.watchingTabs = false
                self.purgeClosedTabs()
            }
        }
    }

    private func purgeClosedTabs() {
        let open = Set(AppModel.shared.tabs.tabs.map { $0.id })
        pages = pages.filter { entry in
            guard let id = entry.value.privateTab else { return true }
            return open.contains(id)
        }
        if pages.values.contains(where: { $0.privateTab != nil }) { watchTabs() }
    }

    private func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    func stop() {
        task?.cancel()
        task = nil
        running = nil
    }

    /// Called when the tab shows another page.
    func pageChanged(to key: String?) {
        if let current = running, current.key != key { stop() }
        failure = nil
    }
}
