import Foundation
import Observation
import FoldCore

enum AssistantMode: String, CaseIterable, Identifiable, Sendable {
    case summary, ask, framing, cleanUp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .summary: return "Summary"
        case .ask: return "Ask"
        case .framing: return "Framing"
        case .cleanUp: return "Clean up"
        }
    }
}

/// Everything made for one page this session. Nothing here is written to disk.
struct PageResults {
    var url: URL
    var title: String
    var paid = false
    var summaries: [SummaryStyle: String] = [:]
    var exchanges: [Exchange] = []
    var framing: BiasReport?
    var hideChoices: [PageBlock]?

    init(url: URL, title: String) {
        self.url = url
        self.title = title
    }
}

@MainActor @Observable
final class AssistantPanelState {
    struct Running {
        var id: Int
        var key: String
        var mode: AssistantMode
        var style: SummaryStyle
        var question: String
        var partial: String
    }

    var mode: AssistantMode = .summary
    var style: SummaryStyle = .brief
    var pages: [String: PageResults] = [:]
    private(set) var running: Running?
    private(set) var failure: (key: String, mode: AssistantMode, message: String)?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID = 0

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
            } catch is CancellationError {
                // Stopped or replaced.
            } catch {
                if id == self.runID && !Task.isCancelled {
                    self.failure = (key: key, mode: mode, message: PageAssistant.message(for: error))
                }
            }
            if id == self.runID { self.running = nil }
        }
    }

    func update(_ id: Int, partial: String) {
        if running?.id == id { running?.partial = partial }
    }

    func save(key: String, url: URL, title: String, paid: Bool, change: (inout PageResults) -> Void) {
        var page = pages[key] ?? PageResults(url: url, title: title)
        page.url = url
        page.title = title
        page.paid = paid
        change(&page)
        pages[key] = page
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
