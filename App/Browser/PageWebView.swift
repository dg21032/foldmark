import UIKit
import WebKit

enum SelectionAction {
    case highlight, note, explain
}

/// Adds Foldmark's actions to the menu that appears over selected text.
/// The approach follows Firefox for iOS (TabWebView, MPL 2.0).
final class PageWebView: WKWebView {
    var onSelection: ((SelectionAction) -> Void)?

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context, onSelection != nil else { return }
        let items = [
            item("Highlight", "highlighter", .highlight),
            item("Add note", "square.and.pencil", .note),
            item("Explain", "text.bubble", .explain)
        ]
        builder.insertChild(UIMenu(options: .displayInline, children: items), atStartOfMenu: .root)
    }

    private func item(_ title: String, _ symbol: String, _ action: SelectionAction) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in
            self?.onSelection?(action)
        }
    }
}
