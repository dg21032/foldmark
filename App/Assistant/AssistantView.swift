import SwiftUI
import UIKit
import FoldCore

/// The assistant panel for one tab.
struct AssistantView: View {
    let tab: BrowserTab

    init(tab: BrowserTab) {
        self.tab = tab
    }

    var body: some View {
        AssistantPanel(tab: tab)
            .id(tab.id)
    }
}

/// Something about to be kept from a private tab.
private struct PrivateSave: Identifiable {
    let id = UUID()
    let message: String
    let action: () -> Void
}

private struct AssistantPanel: View {
    let tab: BrowserTab

    @Environment(AppModel.self) private var app
    @State private var question = ""
    @State private var hideRequest = ""
    @State private var unchecked: Set<String> = []
    @State private var quoteToSave: String?
    @State private var privateSave: PrivateSave?
    @State private var status: String?

    private var assistant: PageAssistant { app.assistant }
    private var state: AssistantPanelState { app.assistant.panelState }

    /// Private tabs get their own entries so their results never show up in another tab.
    private var key: String? {
        AssistantPanel.key(for: tab)
    }

    @MainActor
    private static func key(for tab: BrowserTab) -> String? {
        guard tab.verdict == .allow, let url = tab.url, let page = PageAssistant.resultKey(url) else { return nil }
        return tab.isPrivate ? tab.id.uuidString + " " + page : page
    }

    /// Reads the page a request was made for, or fails if the tab has moved on.
    @MainActor
    private static func read(_ tab: BrowserTab, expecting key: String) async throws -> (url: URL, article: Article) {
        let article = try await PageAssistant.readPage(tab)
        guard let url = tab.url, AssistantPanel.key(for: tab) == key else { throw AssistantError.noPage }
        return (url, article)
    }

    /// Drops results made from an earlier load of this page.
    private func dropStale() {
        guard let key, let page = state.pages[key], let article = tab.article, let now = tab.url,
              let source = URL(string: article.url), PageAssistant.resultKey(source) == PageAssistant.resultKey(now),
              page.fingerprint != article.text.hashValue else { return }
        state.pages[key] = nil
    }

    private var results: PageResults? {
        guard let key else { return nil }
        return state.pages[key]
    }

    private var running: AssistantPanelState.Running? {
        guard let current = state.running, current.key == key, current.mode == state.mode else { return nil }
        return current
    }

    private var ready: Bool { assistant.availability == .ready }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                modeButtons
                    .confirmationDialog(
                        "Keep this from a private tab?",
                        isPresented: Binding(get: { privateSave != nil }, set: { if !$0 { privateSave = nil } }),
                        titleVisibility: .visible,
                        presenting: privateSave
                    ) { save in
                        Button("Save") { save.action() }
                        Button("Cancel", role: .cancel) {}
                    } message: { save in
                        Text(save.message)
                    }
                if case .unavailable(let message) = assistant.availability {
                    Text(message)
                        .foregroundStyle(.secondary)
                }
                if let key {
                    content(key)
                } else {
                    Text("Open a web page to use the assistant.")
                        .foregroundStyle(.secondary)
                }
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text("Made on this iPhone by Apple Intelligence. Check anything important.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistantPanel")
        .onChange(of: key, initial: true) { _, newKey in
            state.pageChanged(to: newKey)
            unchecked = []
            quoteToSave = nil
            privateSave = nil
            status = nil
        }
        .onChange(of: tab.article == nil, initial: true) { _, loading in
            if !loading { dropStale() }
        }
        .confirmationDialog(
            "Highlight this on the page?",
            isPresented: Binding(get: { quoteToSave != nil }, set: { if !$0 { quoteToSave = nil } }),
            titleVisibility: .visible,
            presenting: quoteToSave
        ) { quote in
            Button("Save highlight") { highlight(quote) }
            Button("Cancel", role: .cancel) {}
        } message: { quote in
            Text(tab.isPrivate ? "This is a private tab, but the highlight will be kept.\n\n\(quote)" : quote)
        }
    }

    private var modeButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(AssistantMode.allCases) { mode in
                    Button(mode.title) {
                        state.mode = mode
                        status = nil
                    }
                    .buttonStyle(.bordered)
                    .tint(state.mode == mode ? Color.accentColor : Color.secondary)
                    .accessibilityAddTraits(state.mode == mode ? .isSelected : [])
                    .accessibilityIdentifier(identifier(for: mode))
                }
            }
        }
    }

    private func identifier(for mode: AssistantMode) -> String {
        switch mode {
        case .summary: return "summaryMode"
        case .ask: return "askMode"
        case .framing: return "framing"
        case .cleanUp: return "cleanUp"
        }
    }

    @ViewBuilder
    private func content(_ key: String) -> some View {
        if results?.paid == true {
            Text("This is a subscriber page. Only the visible text was used.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        switch state.mode {
        case .summary: summaryContent(key)
        case .ask: askContent(key)
        case .framing: framingContent(key)
        case .cleanUp: cleanUpContent(key)
        }
        if let running {
            HStack {
                ProgressView()
                Text(assistant.progress ?? "Working")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Stop", systemImage: "stop.circle") { state.stop() }
            }
            .accessibilityElement(children: .contain)
            .id(running.id)
        }
        if let failure = state.failure, failure.key == key, failure.mode == state.mode {
            Text(failure.message)
                .foregroundStyle(.red)
        }
    }

    // MARK: - Summary

    @ViewBuilder
    private func summaryContent(_ key: String) -> some View {
        @Bindable var panel = state
        HStack {
            Picker("Style", selection: $panel.style) {
                ForEach(SummaryStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
            Spacer()
            Button("Summarize", systemImage: "text.alignleft") { summarize(key) }
                .buttonStyle(.borderedProminent)
                .disabled(!ready)
                .accessibilityIdentifier("summarize")
        }
        if let running, running.style == state.style {
            AssistantText(text: running.partial)
        } else if let text = results?.summaries[state.style] {
            AssistantText(text: text)
            actions(for: text)
        }
    }

    private func summarize(_ key: String) {
        let tab = self.tab
        let assistant = self.assistant
        let state = self.state
        let style = state.style
        status = nil
        state.start(key: key, mode: .summary) { id in
            let (url, article) = try await AssistantPanel.read(tab, expecting: key)
            var last = ""
            for try await text in assistant.summary(of: article, style: style) {
                last = text
                state.update(id, partial: text)
            }
            try Task.checkCancellation()
            state.save(key: key, tab: tab, url: url, article: article) {
                $0.summaries[style] = last
            }
        }
    }

    // MARK: - Ask

    @ViewBuilder
    private func askContent(_ key: String) -> some View {
        ForEach(results?.exchanges ?? []) { exchange in
            VStack(alignment: .leading, spacing: 8) {
                Text(exchange.question)
                    .font(.headline)
                AssistantText(text: exchange.answer)
                actions(for: exchange.question + "\n\n" + exchange.answer)
            }
        }
        if let running {
            Text(running.question)
                .font(.headline)
            AssistantText(text: running.partial)
        }
        HStack {
            TextField("Ask about this page", text: $question)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit { ask(key) }
                .accessibilityIdentifier("askField")
            Button("Send", systemImage: "arrow.up.circle.fill") { ask(key) }
                .labelStyle(.iconOnly)
                .font(.title2)
                .disabled(!ready || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("askSend")
        }
    }

    private func ask(_ key: String) {
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ready, !asked.isEmpty else { return }
        let tab = self.tab
        let assistant = self.assistant
        let state = self.state
        let history = results?.exchanges ?? []
        let typed = $question
        question = ""
        status = nil
        state.start(key: key, mode: .ask, question: asked) { id in
            do {
                let (url, article) = try await AssistantPanel.read(tab, expecting: key)
                var last = ""
                for try await text in assistant.answer(asked, about: article, history: history) {
                    last = text
                    state.update(id, partial: text)
                }
                try Task.checkCancellation()
                state.save(key: key, tab: tab, url: url, article: article) {
                    $0.exchanges.append(Exchange(question: asked, answer: last))
                }
            } catch {
                // Give the question back so it can be sent again.
                if typed.wrappedValue.isEmpty { typed.wrappedValue = asked }
                throw error
            }
        }
    }

    // MARK: - Framing

    @ViewBuilder
    private func framingContent(_ key: String) -> some View {
        Button("Check framing", systemImage: "text.magnifyingglass") { checkFraming(key) }
            .buttonStyle(.borderedProminent)
            .disabled(!ready || running != nil)
            .accessibilityIdentifier("checkFraming")
        if let report = results?.framing {
            section("Kind of piece", sentenceCase(report.kind))
            section("Main claim", report.mainClaim)
            VStack(alignment: .leading, spacing: 8) {
                Text("Wording to notice")
                    .font(.headline)
                if report.examples.isEmpty {
                    Text(report.emptyNote)
                }
                ForEach(report.examples) { example in
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            tapped(example.quote)
                        } label: {
                            Text(verbatim: "“\(example.quote)”")
                                .italic()
                                .multilineTextAlignment(.leading)
                        }
                        .accessibilityHint("Saves or shows this highlight on the page")
                        Text(example.technique)
                            .font(.subheadline.weight(.semibold))
                        Text(example.why)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            section("Sourcing", sentenceCase(report.sourcing))
            if !report.missingPerspectives.isEmpty {
                section("Views not represented", report.missingPerspectives.map { "• " + $0 }.joined(separator: "\n"))
            }
            Text(report.limits)
                .font(.footnote)
                .foregroundStyle(.secondary)
            actions(for: report.plainText)
        }
    }

    private func sentenceCase(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(text)
                .textSelection(.enabled)
        }
    }

    private func checkFraming(_ key: String) {
        let tab = self.tab
        let assistant = self.assistant
        let state = self.state
        status = nil
        state.start(key: key, mode: .framing) { _ in
            let (url, article) = try await AssistantPanel.read(tab, expecting: key)
            let report = try await assistant.biasReport(for: article)
            try Task.checkCancellation()
            state.save(key: key, tab: tab, url: url, article: article) {
                $0.framing = report
            }
        }
    }

    private func tapped(_ quote: String) {
        guard let url = tab.url, let page = PageKey(url) else { return }
        if let note = app.notes.notes(for: page).first(where: { $0.anchor?.exact == quote }) {
            tab.scrollToHighlight(note.id)
        } else {
            quoteToSave = quote
        }
    }

    private func highlight(_ quote: String) {
        quoteToSave = nil
        guard let page = results else { return }
        let anchor = TextAnchor(exact: quote, prefix: "", suffix: "")
        guard let note = app.notes.add(text: "", url: page.url, title: page.title, anchor: anchor, color: .yellow) else {
            status = "Couldn't save that highlight."
            return
        }
        status = "Highlight saved."
        let tab = self.tab
        tab.refreshHighlights()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            tab.scrollToHighlight(note.id)
        }
    }

    // MARK: - Clean up

    @ViewBuilder
    private func cleanUpContent(_ key: String) -> some View {
        if tab.article?.access == .paid || results?.paid == true {
            Text("Clean up is off on subscriber pages.")
                .foregroundStyle(.secondary)
        } else {
            TextField("What should go? Sidebar, related stories…", text: $hideRequest)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.search)
                .onSubmit { findBlocks(key) }
                .accessibilityIdentifier("cleanUpField")
            Button("Preview", systemImage: "eye") { findBlocks(key) }
                .buttonStyle(.bordered)
                .disabled(!ready || running != nil || hideRequest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("cleanUpPreview")
            if let choices = results?.hideChoices {
                if choices.isEmpty {
                    Text("Nothing on this page clearly matches.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(choices, id: \.selector) { block in
                        Toggle(isOn: Binding(
                            get: { !unchecked.contains(block.selector) },
                            set: { on in
                                if on { unchecked.remove(block.selector) } else { unchecked.insert(block.selector) }
                            })
                        ) {
                            VStack(alignment: .leading) {
                                Text(block.label)
                                Text(block.text)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                    Button("Hide", systemImage: "eye.slash") {
                        if tab.isPrivate {
                            privateSave = PrivateSave(message: "The rule is saved and names this site.") {
                                hide(choices, key: key)
                            }
                        } else {
                            hide(choices, key: key)
                        }
                    }
                        .buttonStyle(.borderedProminent)
                        .disabled(choices.allSatisfy { unchecked.contains($0.selector) })
                        .accessibilityIdentifier("cleanUpHide")
                }
            }
        }
    }

    private func findBlocks(_ key: String) {
        let request = hideRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ready, !request.isEmpty else { return }
        let tab = self.tab
        let assistant = self.assistant
        let state = self.state
        unchecked = []
        status = nil
        state.start(key: key, mode: .cleanUp) { _ in
            let (url, article) = try await AssistantPanel.read(tab, expecting: key)
            guard article.access != .paid else { throw AssistantError.noPage }
            let outline = await tab.pageOutline()
            try Task.checkCancellation()
            let chosen = try await assistant.blocksToHide(request, in: outline)
            try Task.checkCancellation()
            guard AssistantPanel.key(for: tab) == key else { throw AssistantError.noPage }
            state.save(key: key, tab: tab, url: url, article: article) {
                $0.hideChoices = chosen
            }
        }
    }

    private func hide(_ choices: [PageBlock], key: String) {
        guard key == self.key, let host = tab.url?.host else { return }
        for block in choices where !unchecked.contains(block.selector) {
            if tab.isPrivate {
                app.features.addTemporaryRule(selector: block.selector, label: block.label, host: host)
            } else {
                app.features.addRule(selector: block.selector, label: block.label, host: host)
            }
        }
        tab.applyFeatureRules()
        state.pages[key]?.hideChoices = nil
        unchecked = []
        status = "Hidden on \(host). You can undo this in Focus."
    }

    // MARK: - Shared

    private func actions(for text: String) -> some View {
        HStack {
            Button("Save as note", systemImage: "note.text.badge.plus") { saveNote(text) }
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = text
                status = "Copied."
            }
        }
        .font(.subheadline)
        .buttonStyle(.bordered)
    }

    private func saveNote(_ text: String) {
        guard let page = results else { return }
        if tab.isPrivate {
            privateSave = PrivateSave(message: "The note and this page's address will be kept after the tab closes.") {
                keep(text, on: page)
            }
        } else {
            keep(text, on: page)
        }
    }

    private func keep(_ text: String, on page: PageResults) {
        let note = app.notes.add(text: text, url: page.url, title: page.title, anchor: nil, color: .yellow)
        status = note == nil ? "Couldn't save that note." : "Saved to notes."
    }
}

/// Model output as inline Markdown. Links are removed, since a page could have talked the model into writing one.
private struct AssistantText: View {
    let text: String

    var body: some View {
        Text(rendered)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rendered: AttributedString {
        let lines = text.components(separatedBy: "\n").map { line -> String in
            if line.hasPrefix("- ") || line.hasPrefix("* ") { return "• " + String(line.dropFirst(2)) }
            return line
        }
        let source = lines.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var result = try? AttributedString(markdown: source, options: options) else {
            return AttributedString(source)
        }
        let linked = result.runs.filter { $0.link != nil }.map { $0.range }
        for range in linked {
            result[range].link = nil
        }
        return result
    }
}
