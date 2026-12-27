import SwiftUI

/// Model output as inline Markdown. Links are removed, since a page could have talked the model into writing one.
struct AssistantText: View {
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
