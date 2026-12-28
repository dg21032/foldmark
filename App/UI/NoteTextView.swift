import FoldCore
import SwiftUI
import UIKit

/// Lets the formatting row act on the text view.
@MainActor
final class NoteTextController {
    fileprivate weak var view: UITextView?
    fileprivate var changed: ((String) -> Void)?

    func apply(_ format: NoteMarkdown.Format) {
        if let edit { show(NoteMarkdown.applying(format, to: edit)) }
    }

    func insertTag() {
        guard let edit else { return }
        var characters = Array(edit.text)
        let at = edit.selection.lowerBound
        let added = at > 0 && !characters[at - 1].isWhitespace ? " #" : "#"
        characters.insert(contentsOf: Array(added), at: at)
        let end = at + added.count
        show(NoteMarkdown.Edit(text: String(characters), selection: end..<end))
    }

    /// The text and its selection, counted in characters.
    private var edit: NoteMarkdown.Edit? {
        guard let view else { return nil }
        let text = view.text ?? ""
        guard let range = Range(view.selectedRange, in: text) else { return nil }
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        return NoteMarkdown.Edit(text: text, selection: start..<(start + text.distance(from: range.lowerBound, to: range.upperBound)))
    }

    /// Changes only the part that differs, so Undo still works.
    fileprivate func show(_ edit: NoteMarkdown.Edit) {
        guard let view else { return }
        let old = Array((view.text ?? "").utf16), new = Array(edit.text.utf16)
        var head = zip(old, new).prefix { $0 == $1 }.count
        // Never between the halves of one character.
        while head > 0, UTF16.isLeadSurrogate(old[head - 1]) { head -= 1 }
        var tail = zip(old[head...].reversed(), new[head...].reversed()).prefix { $0 == $1 }.count
        while tail > 0, UTF16.isTrailSurrogate(old[old.count - tail]) { tail -= 1 }
        let added = String(decoding: new[head..<(new.count - tail)], as: UTF16.self)
        if let start = view.position(from: view.beginningOfDocument, offset: head),
           let end = view.position(from: view.beginningOfDocument, offset: old.count - tail),
           let range = view.textRange(from: start, to: end) {
            view.replace(range, withText: added)
        }
        if view.text != edit.text { view.text = edit.text }
        let lower = edit.text.index(edit.text.startIndex, offsetBy: edit.selection.lowerBound)
        let upper = edit.text.index(edit.text.startIndex, offsetBy: edit.selection.upperBound)
        view.selectedRange = NSRange(lower..<upper, in: edit.text)
        changed?(edit.text)
    }
}

/// A text view that carries lists on at the moment Return is pressed, which SwiftUI's own editor can't.
struct NoteTextView: UIViewRepresentable {
    @Binding var text: String
    let controller: NoteTextController

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, controller: controller) }

    func makeUIView(context: Context) -> UITextView {
        let view = FocusingTextView()
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 24, right: 0)
        view.alwaysBounceVertical = true
        view.text = text
        view.accessibilityLabel = "Note"
        view.accessibilityIdentifier = "noteText"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        controller.view = view
        controller.changed = { [text = $text] in text.wrappedValue = $0 }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.text = $text
        // Not while a word is being composed, as in Japanese.
        if view.text != text && view.markedTextRange == nil { view.text = text }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        private let controller: NoteTextController

        init(text: Binding<String>, controller: NoteTextController) {
            self.text = text
            self.controller = controller
        }

        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.text
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText added: String) -> Bool {
            let old = textView.text ?? ""
            guard added == "\n", range.length == 0, let place = Range(range, in: old) else { return true }
            var new = old
            new.insert("\n", at: place.lowerBound)
            let cursor = old.distance(from: old.startIndex, to: place.lowerBound) + 1
            guard let next = NoteMarkdown.continuingList(from: old, to: NoteMarkdown.Edit(text: new, selection: cursor..<cursor)) else { return true }
            controller.show(next)
            return false
        }
    }
}

private final class FocusingTextView: UITextView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        becomeFirstResponder()
        selectedRange = NSRange(location: (text as NSString).length, length: 0)
    }
}
