import FoldCore
import SwiftUI
import UIKit

/// The look shared by everything in the notebook.
struct NotebookCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Headings, lists, tasks and quotes, one line at a time.
struct MarkdownText: View {
    let text: String
    let links: Bool
    /// How many lines to show before "Show more". Nil shows everything.
    var limit: Int?
    var toggle: ((Int) -> Void)?

    @Environment(AppModel.self) private var app

    var body: some View {
        let blocks = NoteMarkdown.blocks(in: text)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(limit.map { Array(blocks.prefix($0)) } ?? blocks) { block in
                row(block).padding(.leading, CGFloat(block.depth) * 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            guard HostName.webHost(of: url) != nil else { return .discarded }
            app.open(url, inNewTab: true)
            return .handled
        })
    }

    private func words(_ block: NoteMarkdown.Block) -> Text {
        Text(AssistantText.inline(block.text, links: links))
    }

    @ViewBuilder private func row(_ block: NoteMarkdown.Block) -> some View {
        switch block.kind {
        case .paragraph:
            words(block)
        case .heading(let level):
            words(block).font(level == 1 ? .title3.bold() : .headline).padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .bullet:
            item(block) { Text(verbatim: "•").accessibilityHidden(true) }
        case .numbered(let number):
            item(block) { Text(verbatim: "\(number).").monospacedDigit() }
        case .quote:
            HStack(spacing: 10) {
                Capsule().fill(.tertiary).frame(width: 3)
                words(block).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .task(let done):
            Button { toggle?(block.id) } label: {
                item(block) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(done ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .strikethrough(done)
                .foregroundStyle(done ? .secondary : .primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(toggle == nil)
            .accessibilityValue(done ? "Done" : "To do")
        }
    }

    private func item<Mark: View>(_ block: NoteMarkdown.Block, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            mark()
            words(block)
        }
    }
}

/// A note as it would sit in a margin: the passage behind a stripe of its colour, your words, then remarks on it.
struct NoteCard: View {
    let note: Note
    /// The tab showing the note's page, when there is one.
    let tab: BrowserTab?

    @Environment(AppModel.self) private var app
    @State private var expanded = false
    @FocusState private var commenting: Bool

    private let shortened = 8

    private var missing: Bool { tab?.missingHighlights.contains(note.id) ?? false }
    private var isLong: Bool { note.text.count > 600 || NoteMarkdown.blocks(in: note.text).count > shortened + 2 }

    /// The structured version of a bias check, while it is still in memory.
    private var report: (BiasReport, PageResults)? {
        guard note.kind == .bias, let tab, let key = Notebook.key(for: tab), let page = app.assistant.panelState.pages[key],
              let framing = page.framing, framing.plainText == note.text else { return nil }
        return (framing, page)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            main
            comments
            footer
        }
        .padding(.leading, 14)
        .overlay(alignment: .leading) {
            Capsule().fill(note.kind == .note ? note.color.swatch : Look.shared.theme.accent.opacity(0.6)).frame(width: 4)
        }
        .modifier(NotebookCard())
        .overlay {
            if app.focusedNoteID == note.id {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(note.color.swatch, lineWidth: 2)
            }
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contextMenu { NoteMenu(note: note) }
        .draggable(note.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap({ UUID(uuidString: $0) }), id != note.id else { return false }
            withAnimation(.snappy) { app.notes.move(id, before: note.id) }
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("noteCard")
    }

    @ViewBuilder private var main: some View {
        if note.isPinned {
            Label("Pinned", systemImage: "pin.fill").font(.caption).foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 8) {
            if !note.title.isEmpty { Text(note.title).font(.subheadline.weight(.semibold)) }
            if let anchor = note.anchor {
                Text(anchor.exact)
                    .font(.system(.subheadline, design: .serif))
                    .foregroundStyle(note.text.isEmpty ? .primary : .secondary)
                    .lineLimit(expanded ? nil : 5)
            }
            if let report, let tab {
                BiasDetails(report: report.0, tab: tab, page: report.1)
            } else if !note.text.isEmpty {
                MarkdownText(text: note.text, links: note.kind == .note, limit: isLong && !expanded ? shortened : nil) { line in
                    app.notes.toggleTask(note.id, line: line)
                }
            }
            if missing {
                Text("Text has changed on the page").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityAction(named: note.anchor == nil ? "Edit" : "Show on page", open)
        if isLong && report == nil {
            Button(expanded ? "Show less" : "Show more") { withAnimation(.snappy) { expanded.toggle() } }
                .font(.footnote.weight(.medium))
                .buttonStyle(.borderless)
        }
        if !note.tags.isEmpty {
            HStack(spacing: 6) {
                ForEach(note.tags.prefix(4), id: \.self) { tag in
                    Button("#" + tag) { app.showTag(tag) }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .accessibilityHint("Shows every note with this tag")
                }
            }
        }
    }

    @ViewBuilder private var comments: some View {
        ForEach(note.comments) { comment in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "arrow.turn.down.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(comment.text).font(.subheadline)
                    Text(comment.createdAt.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .contextMenu {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = comment.text }
                Button("Delete comment", systemImage: "trash", role: .destructive) { app.notes.deleteComment(comment.id, from: note.id) }
            }
        }
        if app.commentingNoteID == note.id {
            @Bindable var app = app
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Add a comment", text: $app.commentText, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($commenting)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityIdentifier("commentText")
                Button("Save comment", systemImage: "arrow.up.circle.fill") {
                    app.notes.addComment(app.commentText, to: note.id)
                    app.commentingNoteID = nil
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .buttonStyle(.borderless)
                .frame(minWidth: 36, minHeight: 36)
                .accessibilityIdentifier("commentSave")
            }
            .onAppear { commenting = true }
        }
    }

    private var footer: some View {
        HStack(spacing: 0) {
            Text((note.kind == .note ? "" : "Apple Intelligence, ") + note.updatedAt.formatted(.relative(presentation: .named)))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            Button("Comment", systemImage: "text.bubble") {
                app.commentingNoteID = app.commentingNoteID == note.id ? nil : note.id
            }
            .frame(width: 44, height: 36)
            .contentShape(Rectangle())
            .accessibilityIdentifier("comment")
            Menu("Note actions", systemImage: "ellipsis") { NoteMenu(note: note) }
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
                .accessibilityIdentifier("noteMenu")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(.trailing, -10)
        .padding(.bottom, -8)
    }

    private func open() {
        if note.anchor != nil {
            app.focusedNoteID = note.id
            app.showOnPage(note)
        } else if note.kind == .note {
            app.edit(note)
        }
    }
}

/// Everything that can be done to a note.
struct NoteMenu: View {
    let note: Note
    @Environment(AppModel.self) private var app

    private var sections: [NoteSection] { app.notes.record(for: note.pageKey).sections }

    var body: some View {
        Button("Edit", systemImage: "pencil") { app.edit(note) }
        Button("Comment", systemImage: "text.bubble") { app.commentingNoteID = note.id }
        if note.anchor != nil {
            Button("Show on page", systemImage: "text.magnifyingglass") { app.showOnPage(note) }
        }
        Button(note.isPinned ? "Unpin" : "Pin to top", systemImage: note.isPinned ? "pin.slash" : "pin") {
            withAnimation(.snappy) { app.notes.setPinned(note.id, !note.isPinned) }
        }
        if !sections.isEmpty {
            Menu("Move to section", systemImage: "folder") {
                ForEach(sections) { section in
                    Button { move(section.id) } label: {
                        if section.id == note.sectionID { Label(section.title, systemImage: "checkmark") } else { Text(section.title) }
                    }
                }
                if note.sectionID != nil { Button("No section") { move(nil) } }
            }
        }
        if note.kind == .note {
            Picker("Color", selection: Binding(get: { note.color }, set: { app.notes.setColor(note.id, $0) })) {
                ForEach(HighlightColor.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .pickerStyle(.menu)
        }
        ShareLink(item: app.notes.markdown(for: [note]))
        Button("Copy", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = [note.anchor?.exact, note.text].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        Button("Delete", systemImage: "trash", role: .destructive) { withAnimation(.snappy) { app.delete(note) } }
    }

    private func move(_ section: UUID?) {
        withAnimation(.snappy) { app.notes.move(note.id, toSection: section) }
    }
}

/// A note in a list of suggestions.
struct NoteSummary: View {
    let note: Note

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule().fill(note.color.swatch).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                if let anchor = note.anchor {
                    Text(anchor.exact).font(.system(.subheadline, design: .serif)).foregroundStyle(.secondary).lineLimit(3)
                }
                if !note.text.isEmpty { Text(NoteMarkdown.plain(note.text)).lineLimit(3) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}

extension HighlightColor {
    var swatch: Color {
        switch self {
        case .yellow: return Color("Highlighter")
        case .green: return .green
        case .blue: return .blue
        case .pink: return .pink
        }
    }
}
