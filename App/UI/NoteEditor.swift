import FoldCore
import SwiftUI

/// Writes a new note, or changes an existing one. All of its state is in `AppModel`.
struct NoteEditor: View {
    @Environment(AppModel.self) private var model
    @State private var warningPrivate = false
    @FocusState private var focused: Bool

    private var existing: Note? {
        guard let id = model.editingNoteID else { return nil }
        return model.notes.notes.first { $0.id == id }
    }

    private var quote: String? {
        model.noteDraft?.anchor?.exact ?? existing?.anchor?.exact
    }

    private var canSave: Bool {
        quote != nil || !model.noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            form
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

    private var form: some View {
        @Bindable var model = model
        return Form {
            if let quote {
                Section("Quote") {
                    Text(quote).font(.system(.body, design: .serif))
                }
            }
            Section("Note") {
                TextField("Write a note", text: $model.noteText, axis: .vertical)
                    .lineLimit(4...12)
                    .focused($focused)
                    .accessibilityIdentifier("noteText")
            }
            Picker("Color", selection: $model.noteColor) {
                ForEach(HighlightColor.allCases, id: \.self) { value in
                    Text(value.rawValue.capitalized).tag(value)
                }
            }
        }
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
        } else if let draft = model.noteDraft {
            model.notes.add(text: model.noteText, url: draft.url, title: draft.title,
                            anchor: draft.anchor, color: model.noteColor)
        }
        model.endNoteEditing()
    }
}
