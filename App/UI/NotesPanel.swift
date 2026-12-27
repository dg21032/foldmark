import FoldCore
import SwiftUI

/// Notes for the page in the current tab.
struct NotesPanel: View {
    @Environment(AppModel.self) private var model
    let tab: BrowserTab
    @State private var editing: Note?
    @State private var deleted: Note?
    @State private var nothingSelected = false

    init(tab: BrowserTab) {
        self.tab = tab
    }

    private var pageNotes: [Note] {
        guard let url = tab.url, let key = PageKey(url) else { return [] }
        return model.notes.notes(for: key)
    }

    private var canAnnotate: Bool {
        guard let url = tab.url else { return false }
        return PageKey(url) != nil && tab.verdict == .allow && tab.error == nil
    }

    var body: some View {
        @Bindable var model = model
        List {
            actions
            status
            notesSection
            Section {
                Button("All notes", systemImage: "books.vertical") { model.show(.allNotes) }
            }
        }
        .sheet(item: $model.noteDraft) { draft in
            NoteEditor(draft: draft)
        }
        .sheet(item: $editing) { note in
            NoteEditor(note: note)
        }
    }

    private var actions: some View {
        Section {
            Button("Add note", systemImage: "square.and.pencil") { addNote() }
                .disabled(!canAnnotate)
                .accessibilityIdentifier("addNote")
            Button("Highlight selection", systemImage: "highlighter") {
                Task { await highlight() }
            }
            .disabled(!canAnnotate || tab.isReading)
            if nothingSelected {
                Text("Select some text on the page first.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let message = model.notes.saveError {
            Text(message).font(.footnote).foregroundStyle(.red)
        }
        if let note = deleted {
            HStack {
                Text("Note deleted")
                Spacer()
                Button("Undo") {
                    model.notes.restore(note)
                    deleted = nil
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var notesSection: some View {
        Section("On this page") {
            if pageNotes.isEmpty {
                Text("No notes yet.").foregroundStyle(.secondary)
            }
            ForEach(pageNotes) { note in
                NoteRow(note: note,
                        missing: tab.missingHighlights.contains(note.id),
                        focused: model.focusedNoteID == note.id,
                        jump: { jump(to: note) },
                        edit: { editing = note })
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(note) }
                }
            }
        }
    }

    private func addNote() {
        guard let url = tab.url else { return }
        nothingSelected = false
        model.noteDraft = NoteDraft(anchor: nil, url: url, title: tab.title)
    }

    private func highlight() async {
        guard let url = tab.url else { return }
        let anchor = await tab.selectionAnchor()
        guard let anchor, tab.url == url else {
            nothingSelected = true
            return
        }
        nothingSelected = false
        model.noteDraft = NoteDraft(anchor: anchor, url: url, title: tab.title)
    }

    private func jump(to note: Note) {
        model.focusedNoteID = note.id
        if note.anchor != nil {
            tab.scrollToHighlight(note.id)
        } else {
            editing = note
        }
    }

    private func delete(_ note: Note) {
        model.notes.delete(note.id)
        deleted = note
    }
}

private struct NoteRow: View {
    let note: Note
    let missing: Bool
    let focused: Bool
    let jump: () -> Void
    let edit: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Button(action: jump) { NoteSummary(note: note, missing: missing) }
                .buttonStyle(.plain)
            Spacer(minLength: 0)
            Button("Edit note", systemImage: "pencil", action: edit)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
        }
        .listRowBackground(focused ? Color("Highlighter").opacity(0.25) : nil)
    }
}

struct NoteSummary: View {
    let note: Note
    var missing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let anchor = note.anchor {
                Text(anchor.exact)
                    .font(.footnote)
                    .lineLimit(3)
                    .padding(.horizontal, 4)
                    .background(note.color.swatch.opacity(0.35))
                    .accessibilityLabel("Highlighted in \(note.color.rawValue): \(anchor.exact)")
            }
            if !note.text.isEmpty {
                Text(note.text)
            }
            if missing {
                Text("Text has changed on the page")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
