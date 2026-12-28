import FoldCore
import SwiftUI
import UIKit

/// Highlights, notes and AI answers for one page, in one place, with one box to write or ask.
struct NotebookView: View {
    let tab: BrowserTab

    @Environment(AppModel.self) private var app
    @FocusState private var writing: Bool
    @State private var privateText: String?
    @State private var status: String?

    init(tab: BrowserTab) {
        self.tab = tab
    }

    private var notebook: Notebook { Notebook(tab: tab) }
    private var state: AssistantPanelState { app.assistant.panelState }
    private var key: String? { Notebook.key(for: tab) }
    private var results: PageResults? { key.flatMap { state.pages[$0] } }
    private var ready: Bool { app.assistant.availability == .ready }

    private var running: AssistantPanelState.Running? {
        guard let current = state.running, current.key == key, current.mode != .cleanUp else { return nil }
        return current
    }

    private var pageKey: PageKey? { tab.url.flatMap { PageKey($0) } }

    private var hasNotes: Bool { pageKey.map { !app.notes.notes(for: $0).isEmpty } ?? false }

    /// Results live in the notebook's sections once kept. These are for private tabs, or when keeping is off.
    private var showsResults: Bool { tab.isPrivate || !app.keepsAnswers }

    private var canWrite: Bool {
        pageKey != nil && tab.verdict == .allow && tab.error == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if canWrite { actions.padding(.horizontal, 16).padding(.vertical, 8) }
            if canWrite, let pageKey, let url = tab.url {
                NotebookPageView(key: pageKey, url: url, title: tab.title, tab: tab) { top }
            } else {
                ScrollView { empty.padding(16) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canWrite { composer }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notebook")
        .onChange(of: key, initial: true) { _, newKey in
            state.pageChanged(to: newKey)
            status = nil
        }
        .onChange(of: tab.article == nil, initial: true) { _, loading in
            if !loading { notebook.dropStale() }
        }
        .alert("Notes from private tabs are kept after the tab closes.",
               isPresented: Binding(get: { privateText != nil }, set: { if !$0 { privateText = nil } })) {
            Button("Keep note") { if let privateText { keep(privateText) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// What is new or under way, above the sections.
    @ViewBuilder private var top: some View {
        unavailable
        ai
        notices
        if !hasNotes && !hasAI { empty }
    }

    // MARK: Actions

    /// All of them in view when they fit; otherwise they scroll, inside the panel only.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            chips(tight: false)
            chips(tight: true)
            ScrollView(.horizontal, showsIndicators: false) { chips(tight: true) }.clipped()
        }
        .buttonStyle(.plain)
        .disabled(!ready || running != nil)
    }

    private func chips(tight: Bool) -> some View {
        HStack(spacing: tight ? 6 : 8) {
            chip("Key points", "highlighter", id: "keyPoints") { notebook.highlightKeyPoints() }
                .disabled(tab.isPrivate)
            Menu {
                ForEach(SummaryStyle.allCases) { style in
                    Button(style.title) { notebook.summarize(style) }
                }
            } label: {
                ChipLabel(title: "Summarize", symbol: "text.alignleft")
            } primaryAction: {
                notebook.summarize(.brief)
            }
            .accessibilityIdentifier("summarize")
            chip("Bias check", "text.magnifyingglass", id: "framing") { notebook.checkFraming() }
        }
        .labelStyle(ChipStyle(tight: tight))
        .fixedSize()
    }

    private func chip(_ title: String, _ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { ChipLabel(title: title, symbol: symbol) }
            .accessibilityIdentifier(id)
    }

    @ViewBuilder private var unavailable: some View {
        if case .unavailable(let message) = app.assistant.availability {
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: AI

    private var hasAI: Bool {
        running != nil || showsResults && hasResults
    }

    private var hasResults: Bool {
        !(results?.summaries.isEmpty ?? true) || !(results?.exchanges.isEmpty ?? true) || results?.framing != nil
    }

    @ViewBuilder private var ai: some View {
        if results?.paid == true {
            Text("This is a subscriber page. Only the visible text was used.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if showsResults, let text = results?.summaries[state.style], running?.mode != .summary {
            AnswerCard(title: "Summary", text: text) { save(text) }
        }
        if showsResults, let report = results?.framing, running?.mode != .framing {
            FramingCard(report: report, tab: tab, page: results) { save(report.plainText) }
        }
        ForEach(showsResults ? results?.exchanges ?? [] : []) { exchange in
            AnswerCard(title: exchange.question, text: exchange.answer) {
                save(exchange.question + "\n\n" + exchange.answer)
            }
        }
        if let running {
            WorkingCard(title: running.mode == .ask ? running.question : running.mode.title,
                        text: running.partial, progress: app.assistant.progress) { state.stop() }
        }
        if let failure = state.failure, failure.key == key, failure.mode != .cleanUp {
            Label(failure.message, systemImage: "exclamationmark.circle").font(.subheadline)
        }
        if let added = results?.added, !added.isEmpty {
            HStack {
                Text(added.count == 1 ? "1 highlight added" : "\(added.count) highlights added")
                Spacer()
                Button("Undo") { notebook.removeAddedHighlights() }.buttonStyle(.borderless)
            }
            .font(.subheadline)
        }
        if showsResults && hasResults {
            Text("Made on this iPhone by Apple Intelligence. Check anything important.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Notes

    @ViewBuilder private var notices: some View {
        ForEach(app.storeNotices, id: \.self) { message in
            Text(message).font(.footnote).foregroundStyle(.red)
        }
        if let status {
            Text(status).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(canWrite ? "Nothing here yet" : "No page open").font(.headline)
            Text(canWrite ? "Select text on the page to highlight it, or write below. Your notes will be here whenever you come back."
                          : "Open a page to take notes on it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    // MARK: Composer

    private var trimmed: String { app.composerText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var composer: some View {
        @Bindable var app = app
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Write a note or ask about this page", text: $app.composerText, axis: .vertical)
                .lineLimit(1...6)
                .focused($writing)
                .accessibilityIdentifier("composer")
            if writing || !trimmed.isEmpty {
                HStack(spacing: 8) {
                    Button("Open in the editor", systemImage: "arrow.up.left.and.arrow.down.right") { openEditor() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("composerExpand")
                    Spacer()
                    Button("Ask", systemImage: "text.bubble") {
                        let question = trimmed
                        app.composerText = ""
                        writing = false
                        notebook.ask(question)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!ready || trimmed.isEmpty)
                    .accessibilityIdentifier("composerAsk")
                    Button("Save note", systemImage: "checkmark") {
                        save(trimmed)
                        if !tab.isPrivate { app.composerText = "" }
                        writing = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmed.isEmpty)
                    .accessibilityIdentifier("composerSave")
                }
                .controlSize(.small)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.08))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .bottom)
        .animation(.snappy(duration: 0.2), value: writing)
    }

    private func openEditor() {
        guard let url = tab.url else { return }
        let text = app.composerText
        app.composerText = ""
        writing = false
        app.writeNote(url: url, title: tab.title, text: text, isPrivate: tab.isPrivate)
    }

    private func save(_ text: String) {
        if tab.isPrivate { privateText = text } else { keep(text) }
    }

    private func keep(_ text: String) {
        guard let url = tab.url else { return }
        let note = app.notes.add(text: text, url: url, title: tab.title, anchor: nil, color: .yellow)
        if note == nil {
            status = "Couldn't save that note."
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if text == trimmed { app.composerText = "" }
        }
    }
}

private struct ChipLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .frame(height: 36)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
    }
}

private struct ChipStyle: LabelStyle {
    let tight: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: tight ? 5 : 7) {
            configuration.icon
            configuration.title
        }
        .font((tight ? Font.footnote : .subheadline).weight(.medium))
        .padding(.horizontal, tight ? 10 : 12)
    }
}

private struct AnswerCard: View {
    let title: String
    let text: String
    let save: () -> Void
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(4)
            AssistantText(text: text)
            CardButtons(text: text, saved: $saved, save: save)
        }
        .modifier(NotebookCard())
    }
}

private struct CardButtons: View {
    let text: String
    @Binding var saved: Bool
    let save: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Button(saved ? "Saved" : "Save as note", systemImage: saved ? "checkmark" : "note.text.badge.plus") {
                save()
                saved = true
            }
            .disabled(saved)
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
        }
        .font(.footnote.weight(.medium))
        .buttonStyle(.borderless)
    }
}

private struct WorkingCard: View {
    let title: String
    let text: String
    let progress: String?
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(3)
                Spacer()
                Button("Stop", systemImage: "stop.fill", action: stop)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            if text.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(progress ?? "Reading the page").font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                AssistantText(text: text)
            }
        }
        .modifier(NotebookCard())
    }
}

private struct FramingCard: View {
    let report: BiasReport
    let tab: BrowserTab
    let page: PageResults?
    let save: () -> Void

    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bias check").font(.subheadline.weight(.semibold))
            BiasDetails(report: report, tab: tab, page: page)
            CardButtons(text: report.plainText, saved: $saved, save: save)
        }
        .modifier(NotebookCard())
    }
}

/// A bias check with quotes that can be tapped to find them on the page.
struct BiasDetails: View {
    let report: BiasReport
    let tab: BrowserTab
    let page: PageResults?

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            line("Kind of piece", report.kind.prefix(1).uppercased() + report.kind.dropFirst())
            line("Main claim", report.mainClaim)
            if report.examples.isEmpty {
                Text(report.emptyNote).font(.subheadline)
            }
            ForEach(report.examples) { example in
                VStack(alignment: .leading, spacing: 3) {
                    Button { show(example) } label: {
                        Text(verbatim: "“\(example.quote)”")
                            .font(.system(.subheadline, design: .serif))
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.borderless)
                    .disabled(tab.isPrivate)
                    .accessibilityHint("Highlights this on the page")
                    Text("\(example.technique). \(example.why)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            line("Sourcing", report.sourcing.prefix(1).uppercased() + report.sourcing.dropFirst())
            if !report.missingPerspectives.isEmpty {
                line("Not represented", report.missingPerspectives.joined(separator: "; "))
            }
            Text(report.limits).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func line(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(text).font(.subheadline)
        }
    }

    /// Shows the quote on the page, keeping it as a highlight the first time.
    private func show(_ example: BiasReport.Example) {
        guard let page, let key = PageKey(page.url) else { return }
        if let note = app.notes.notes(for: key).first(where: { $0.anchor?.exact == example.quote }) {
            tab.scrollToHighlight(note.id)
            return
        }
        let anchor = TextAnchor(exact: example.quote, prefix: "", suffix: "")
        guard let note = app.notes.add(text: example.technique, url: page.url, title: page.title, anchor: anchor, color: .pink) else { return }
        let tab = self.tab
        tab.refreshHighlights()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            tab.scrollToHighlight(note.id)
        }
    }
}
