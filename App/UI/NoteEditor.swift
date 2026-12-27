import FoldCore
import SwiftUI

/// Writes a new note from a draft, or changes an existing one.
struct NoteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let draft: NoteDraft?
    private let note: Note?
    @State private var text: String
    @State private var color: HighlightColor
    @FocusState private var focused: Bool

    init(draft: NoteDraft) {
        self.draft = draft
        self.note = nil
        _text = State(initialValue: "")
        _color = State(initialValue: .yellow)
    }

    init(note: Note) {
        self.draft = nil
        self.note = note
        _text = State(initialValue: note.text)
        _color = State(initialValue: note.color)
    }

    private var quote: String? {
        draft?.anchor?.exact ?? note?.anchor?.exact
    }

    private var canSave: Bool {
        quote != nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if let quote {
                    Section("Quote") {
                        Text(quote).font(.system(.body, design: .serif))
                    }
                }
                Section("Note") {
                    TextField("Write a note", text: $text, axis: .vertical)
                        .lineLimit(4...12)
                        .focused($focused)
                        .accessibilityIdentifier("noteText")
                }
                Picker("Colour", selection: $color) {
                    ForEach(HighlightColor.allCases, id: \.self) { value in
                        Text(value.rawValue.capitalized).tag(value)
                    }
                }
            }
            .navigationTitle(note == nil ? "New note" : "Edit note")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("saveNote")
                }
            }
        }
        .onAppear { focused = true }
    }

    private func save() {
        if let note {
            model.notes.update(note.id, text: text, color: color)
        } else if let draft {
            model.notes.add(text: text, url: draft.url, title: draft.title, anchor: draft.anchor, color: color)
        }
        dismiss()
    }
}
