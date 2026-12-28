import FoldCore
import Foundation

/// What the notebook can do for the page in one tab. Views, the selection menu and demos all go through this.
@MainActor
struct Notebook {
    let tab: BrowserTab

    private var app: AppModel { AppModel.shared }
    private var assistant: PageAssistant { app.assistant }
    private var state: AssistantPanelState { app.assistant.panelState }

    /// Private tabs get their own entries so their results never show up in another tab.
    static func key(for tab: BrowserTab) -> String? {
        guard tab.verdict == .allow, let url = tab.url, let page = PageAssistant.resultKey(url) else { return nil }
        return tab.isPrivate ? tab.id.uuidString + " " + page : page
    }

    /// Reads the page a request was made for, or fails if the tab has moved on.
    private static func read(_ tab: BrowserTab, expecting key: String) async throws -> (url: URL, article: Article) {
        let article = try await PageAssistant.readPage(tab)
        guard let url = tab.url, Notebook.key(for: tab) == key else { throw AssistantError.noPage }
        return (url, article)
    }

    /// Results stay in the notebook under their page, except from private tabs or when that is turned off.
    private static func keep(_ kind: NoteKind, heading: String, text: String, tab: BrowserTab, url: URL, article: Article) {
        guard !tab.isPrivate, AppModel.shared.keepsAnswers else { return }
        AppModel.shared.notes.keep(kind, heading: heading, text: text, url: url,
                                   title: article.title.isEmpty ? tab.title : article.title)
    }

    static func heading(for style: SummaryStyle) -> String {
        style == .simple ? "Summary in plain words" : style.title + " summary"
    }

    func summarize(_ style: SummaryStyle) {
        guard let key = Notebook.key(for: tab) else { return }
        let (tab, assistant, state) = (self.tab, self.assistant, self.state)
        state.style = style
        state.start(key: key, mode: .summary) { id in
            let (url, article) = try await Notebook.read(tab, expecting: key)
            var last = ""
            for try await text in assistant.summary(of: article, style: style) {
                last = text
                state.update(id, partial: text)
            }
            try Task.checkCancellation()
            state.save(key: key, tab: tab, url: url, article: article) { $0.summaries[style] = last }
            Notebook.keep(.summary, heading: Notebook.heading(for: style), text: last, tab: tab, url: url, article: article)
        }
    }

    func ask(_ question: String) {
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, let key = Notebook.key(for: tab) else { return }
        let (tab, assistant, state, app) = (self.tab, self.assistant, self.state, self.app)
        let history = state.pages[key]?.exchanges ?? []
        state.start(key: key, mode: .ask, question: asked) { id in
            do {
                let (url, article) = try await Notebook.read(tab, expecting: key)
                var last = ""
                for try await text in assistant.answer(asked, about: article, history: history) {
                    last = text
                    state.update(id, partial: text)
                }
                try Task.checkCancellation()
                state.save(key: key, tab: tab, url: url, article: article) {
                    $0.exchanges.append(Exchange(question: asked, answer: last))
                }
                Notebook.keep(.answer, heading: asked, text: last, tab: tab, url: url, article: article)
            } catch {
                // Give the question back so it can be sent again.
                if !Task.isCancelled && Notebook.key(for: tab) == key { app.restoreDraft(asked, key: key) }
                throw error
            }
        }
    }

    func checkFraming() {
        guard let key = Notebook.key(for: tab) else { return }
        let (tab, assistant, state) = (self.tab, self.assistant, self.state)
        state.start(key: key, mode: .framing) { _ in
            let (url, article) = try await Notebook.read(tab, expecting: key)
            let report = try await assistant.biasReport(for: article)
            try Task.checkCancellation()
            state.save(key: key, tab: tab, url: url, article: article) { $0.framing = report }
            Notebook.keep(.bias, heading: "", text: report.plainText, tab: tab, url: url, article: article)
        }
    }

    /// Finds the passages that matter and keeps them as highlights with margin notes.
    func highlightKeyPoints() {
        guard let key = Notebook.key(for: tab) else { return }
        let (tab, assistant, state, notes) = (self.tab, self.assistant, self.state, self.app.notes)
        state.start(key: key, mode: .keyPoints) { _ in
            let (url, article) = try await Notebook.read(tab, expecting: key)
            let points = try await assistant.keyPoints(of: article)
            try Task.checkCancellation()
            guard Notebook.key(for: tab) == key, let page = PageKey(url) else { throw AssistantError.noPage }
            let kept = Set(notes.notes(for: page).compactMap { $0.anchor?.exact })
            let title = article.title.isEmpty ? tab.title : article.title
            // The store lists the newest first, so add from the end to keep page order.
            let added = points.filter { !kept.contains($0.quote) }.reversed().compactMap { point in
                notes.add(text: point.note, url: url, title: title,
                          anchor: TextAnchor(exact: point.quote, prefix: "", suffix: ""), color: .blue)?.id
            }
            state.save(key: key, tab: tab, url: url, article: article) { $0.added = added }
        }
    }

    func removeAddedHighlights() {
        guard let key = Notebook.key(for: tab), let added = state.pages[key]?.added else { return }
        added.forEach { app.notes.delete($0) }
        state.pages[key]?.added = []
    }

    /// Drops results made from an earlier load of this page.
    func dropStale() {
        guard let key = Notebook.key(for: tab), let page = state.pages[key], let article = tab.article, let now = tab.url,
              let source = URL(string: article.url), PageAssistant.resultKey(source) == PageAssistant.resultKey(now),
              page.fingerprint != article.text.hashValue else { return }
        state.pages[key] = nil
    }
}
