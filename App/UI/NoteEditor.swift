import FoldCore
import SwiftUI

/// Writes a new note, or changes an existing one. Its text, color and section are in `AppModel`,
/// so folding the phone keeps them.
struct NoteEditor: View {
    @Environment(AppModel.self) private var model
    @State private var warningPrivate = false
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    private var existing: Note? { model.editingNoteID.flatMap { model.notes.note($0) } }
    private var quote: String? { model.noteDraft?.anchor?.exact ?? existing?.anchor?.exact }
    private var pageKey: PageKey? { existing?.pageKey ?? model.noteDraft.flatMap { PageKey($0.url) } }
    private var pageTitle: String { existing?.pageTitle ?? model.noteDraft?.title ?? "" }
    private var isAnswer: Bool { existing.map { $0.kind != .note } ?? false }

    private var canSave: Bool {
        quote != nil || !model.noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                context
                writing
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { formats }
            .navigationTitle(model.editingNoteID == nil ? "New note" : "Edit note")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { items }
        }
        .interactiveDismissDisabled()
        .onAppear { focused = true }
        .alert("Notes from private tabs are kept after the tab closes.", isPresented: $warningPrivate) {
            Button("Keep note") { commit() }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Parts

    private var context: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            if !pageTitle.isEmpty {
                Text(pageTitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            if let quote {
                HStack(spacing: 12) {
                    Capsule().fill(model.noteColor.swatch).frame(width: 4)
                    Text(quote).font(.system(.subheadline, design: .serif)).lineLimit(3)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 4) {
                if !isAnswer { colors }
                Spacer(minLength: 0)
                section
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private var colors: some View {
        ForEach(HighlightColor.allCases, id: \.self) { color in
            let chosen = model.noteColor == color
            Button { model.noteColor = color } label: {
                Circle().fill(color.swatch).frame(width: 24, height: 24)
                    .padding(4)
                    .overlay { if chosen { Circle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 2) } }
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(color.rawValue.capitalized)
            .accessibilityAddTraits(chosen ? [.isSelected] : [])
        }
    }

    @ViewBuilder private var section: some View {
        @Bindable var model = model
        let sections = pageKey.map { model.notes.record(for: $0).sections } ?? []
        if !sections.isEmpty {
            Picker("Section", selection: $model.noteSection) {
                Text("No section").tag(UUID?.none)
                ForEach(sections) { Text($0.title).tag(UUID?.some($0.id)) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("noteSection")
        }
    }

    private var writing: some View {
        @Bindable var model = model
        return TextEditor(text: $model.noteText, selection: $selection)
            .focused($focused)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if model.noteText.isEmpty {
                    Text("Write a note. Use #tags to find it later.")
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 15)
            .onChange(of: model.noteText) { old, new in continueList(old, new) }
            .accessibilityLabel("Note")
            .accessibilityIdentifier("noteText")
    }

    private var formats: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                format("To do", "checklist", .task)
                format("Bullets", "list.bullet", .bullet)
                format("Numbers", "list.number", .numbered)
                format("Heading", "textformat.size", .heading)
                format("Bold", "bold", .bold)
                format("Italic", "italic", .italic)
                format("Quote", "text.quote", .quote)
                Button("Tag", systemImage: "number") { insertTag() }
                    .frame(width: 48, height: 44)
                    .contentShape(Rectangle())
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
        }
        .frame(height: 48)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func format(_ title: String, _ symbol: String, _ format: NoteMarkdown.Format) -> some View {
        Button(title, systemImage: symbol) { show(NoteMarkdown.applying(format, to: edit)) }
            .frame(width: 48, height: 44)
            .contentShape(Rectangle())
            .accessibilityIdentifier("format-\(format.rawValue)")
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", systemImage: "xmark") { model.endNoteEditing() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", systemImage: "checkmark") { save() }
                .disabled(!canSave)
                .accessibilityIdentifier("saveNote")
        }
    }

    // MARK: Editing

    /// The text and its selection, counted in characters. Without a selection, the end.
    private var edit: NoteMarkdown.Edit {
        let text = model.noteText
        var range = text.endIndex..<text.endIndex
        if let selection, case .selection(let found) = selection.indices, found.upperBound <= text.endIndex { range = found }
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        return NoteMarkdown.Edit(text: text, selection: start..<(start + text.distance(from: range.lowerBound, to: range.upperBound)))
    }

    private func show(_ edit: NoteMarkdown.Edit) {
        model.noteText = edit.text
        let lower = edit.text.index(edit.text.startIndex, offsetBy: edit.selection.lowerBound)
        let upper = edit.text.index(edit.text.startIndex, offsetBy: edit.selection.upperBound)
        selection = lower == upper ? TextSelection(insertionPoint: lower) : TextSelection(range: lower..<upper)
    }

    private func insertTag() {
        let edit = self.edit
        var characters = Array(edit.text)
        let at = edit.selection.lowerBound
        let added = at > 0 && !characters[at - 1].isWhitespace ? " #" : "#"
        characters.insert(contentsOf: Array(added), at: at)
        let end = at + added.count
        show(NoteMarkdown.Edit(text: String(characters), selection: end..<end))
    }

    private func continueList(_ old: String, _ new: String) {
        // The selection may not have caught up yet, so find where Return was typed.
        guard new.count == old.count + 1 else { return }
        let cursor = zip(old, new).prefix { $0 == $1 }.count + 1
        if let next = NoteMarkdown.continuingList(from: old, to: NoteMarkdown.Edit(text: new, selection: cursor..<cursor)) {
            show(next)
        }
    }

    // MARK: Saving

    private func save() {
        if model.noteDraft != nil && model.draftIsPrivate {
            warningPrivate = true
        } else {
            commit()
        }
    }

    private func commit() {
        if let note = existing {
            model.notes.update(note.id, text: model.noteText, color: model.noteColor)
            model.notes.move(note.id, toSection: model.noteSection)
        } else if let draft = model.noteDraft {
            model.notes.add(text: model.noteText, url: draft.url, title: draft.title,
                            anchor: draft.anchor, color: model.noteColor, section: model.noteSection)
        }
        model.endNoteEditing()
    }
}
