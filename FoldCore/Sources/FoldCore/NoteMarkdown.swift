import Foundation

/// The small part of Markdown that notes use, read line by line.
public enum NoteMarkdown {
    public struct Block: Identifiable, Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case paragraph, heading(Int), bullet, numbered(Int), task(done: Bool), quote
        }

        /// The line it came from.
        public let id: Int
        public let kind: Kind
        /// Steps of indentation, for lists.
        public let depth: Int
        public let text: String
    }

    public static func blocks(in text: String) -> [Block] {
        var result: [Block] = []
        for (index, line) in lines(of: text).enumerated() {
            let block: Block = parse(line, id: index)
            if !block.text.isEmpty || block.kind != .paragraph {
                result.append(block)
            }
        }
        return result
    }

    private static func lines(of text: String) -> [String] {
        return text.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map { String($0) }
    }

    private static func parse(_ line: String, id: Int) -> Block {
        let indent: Int = line.prefix { $0 == " " }.count
        let depth: Int = min(indent / 2, 4)
        let body: String = String(line.dropFirst(indent))
        if let marker = marker(of: body) {
            let rest: String = String(body.dropFirst(marker.length)).trimmingCharacters(in: .whitespaces)
            return Block(id: id, kind: marker.kind, depth: depth, text: rest)
        }
        return Block(id: id, kind: .paragraph, depth: 0, text: body.trimmingCharacters(in: .whitespaces))
    }

    /// What a line starts with, and how many characters that takes.
    private static func marker(of body: String) -> (kind: Block.Kind, length: Int)? {
        for start in ["- [ ] ", "* [ ] "] where body.hasPrefix(start) {
            return (.task(done: false), 6)
        }
        for start in ["- [x] ", "- [X] ", "* [x] ", "* [X] "] where body.hasPrefix(start) {
            return (.task(done: true), 6)
        }
        for start in ["- ", "* ", "• "] where body.hasPrefix(start) {
            return (.bullet, 2)
        }
        if body.hasPrefix("> ") {
            return (.quote, 2)
        }
        let hashes: Int = body.prefix { $0 == "#" }.count
        if (1...3).contains(hashes), body.dropFirst(hashes).first == " " {
            return (.heading(hashes), hashes + 1)
        }
        let digits: Substring = body.prefix { $0.isASCII && $0.isNumber }
        if (1...3).contains(digits.count), body.dropFirst(digits.count).hasPrefix(". "), let number = Int(digits) {
            return (.numbered(number), digits.count + 2)
        }
        return nil
    }

    /// One line without the marks, for lists of notes.
    public static func plain(_ text: String) -> String {
        return blocks(in: text).map { $0.text.replacingOccurrences(of: "**", with: "") }.joined(separator: ", ")
    }

    /// Ticks or clears the task on a line. Other lines are left alone.
    public static func togglingTask(in text: String, line: Int) -> String {
        var all: [String] = lines(of: text)
        guard all.indices.contains(line), let open = all[line].firstIndex(of: "["),
              case .task(let done) = parse(all[line], id: line).kind else {
            return text
        }
        let mark: String.Index = all[line].index(after: open)
        all[line].replaceSubrange(mark...mark, with: done ? " " : "x")
        return all.joined(separator: "\n")
    }

    /// #words, lowercase and each once. A tag has a letter in it, so "#3" is only a number.
    public static func tags(in text: String) -> [String] {
        var result: [String] = []
        var previous: Character = " "
        var index: String.Index = text.startIndex
        while index < text.endIndex {
            let character: Character = text[index]
            let next: String.Index = text.index(after: index)
            if character == "#", !previous.isLetter, !previous.isNumber, previous != "#", previous != "/", previous != "&" {
                let word: Substring = text[next...].prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
                let tag: String = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
                if tag.contains(where: { $0.isLetter }), !result.contains(tag) {
                    result.append(tag)
                }
            }
            previous = character
            index = next
        }
        return result
    }

    // MARK: Writing

    public enum Format: String, CaseIterable, Sendable {
        case bold, italic, heading, bullet, numbered, task, quote
    }

    /// Text with the part that is selected, counted in characters.
    public struct Edit: Hashable, Sendable {
        public var text: String
        public var selection: Range<Int>

        public init(text: String, selection: Range<Int>) {
            self.text = text
            self.selection = selection
        }
    }

    /// Applies a format to the selection, or takes it off when it is already there.
    public static func applying(_ format: Format, to edit: Edit) -> Edit {
        let characters: [Character] = Array(edit.text)
        let lower: Int = min(max(edit.selection.lowerBound, 0), characters.count)
        let upper: Int = min(max(edit.selection.upperBound, lower), characters.count)
        switch format {
        case .bold: return wrapping(characters, lower..<upper, mark: "**")
        case .italic: return wrapping(characters, lower..<upper, mark: "_")
        case .heading: return prefixing(characters, lower..<upper) { _ in "## " }
        case .bullet: return prefixing(characters, lower..<upper) { _ in "- " }
        case .numbered: return prefixing(characters, lower..<upper) { "\($0 + 1). " }
        case .task: return prefixing(characters, lower..<upper) { _ in "- [ ] " }
        case .quote: return prefixing(characters, lower..<upper) { _ in "> " }
        }
    }

    private static func wrapping(_ characters: [Character], _ range: Range<Int>, mark: String) -> Edit {
        let marks: [Character] = Array(mark)
        let size: Int = marks.count
        let before: Int = range.lowerBound - size
        if before >= 0, range.upperBound + size <= characters.count,
           Array(characters[before..<range.lowerBound]) == marks,
           Array(characters[range.upperBound..<(range.upperBound + size)]) == marks {
            let text: [Character] = Array(characters[..<before]) + Array(characters[range])
                + Array(characters[(range.upperBound + size)...])
            return Edit(text: String(text), selection: before..<(before + range.count))
        }
        let text: [Character] = Array(characters[..<range.lowerBound]) + marks + Array(characters[range]) + marks
            + Array(characters[range.upperBound...])
        return Edit(text: String(text), selection: (range.lowerBound + size)..<(range.upperBound + size))
    }

    private static func prefixing(_ characters: [Character], _ range: Range<Int>, mark: (Int) -> String) -> Edit {
        var start: Int = range.lowerBound
        while start > 0, !characters[start - 1].isNewline {
            start -= 1
        }
        var end: Int = range.upperBound
        while end < characters.count, !characters[end].isNewline {
            end += 1
        }
        let old: [String] = lines(of: String(characters[start..<end]))
        let bodies: [(indent: String, mark: String, rest: String)] = old.map { (line: String) in
            let indent: String = String(line.prefix { $0 == " " })
            let body: String = String(line.dropFirst(indent.count))
            let length: Int = marker(of: body)?.length ?? 0
            return (indent, String(body.prefix(length)), String(body.dropFirst(length)))
        }
        let already: Bool = bodies.enumerated().allSatisfy { $0.element.mark == mark($0.offset) }
        let new: [String] = bodies.enumerated().map { (index: Int, line) in
            line.indent + (already ? "" : mark(index)) + line.rest
        }
        let block: String = new.joined(separator: "\n")
        let text: String = String(characters[..<start]) + block + String(characters[end...])
        if range.isEmpty {
            // Keep the cursor at the same letter.
            let moved: Int = max(start, range.lowerBound + block.count - (end - start))
            return Edit(text: text, selection: moved..<moved)
        }
        return Edit(text: text, selection: start..<(start + block.count))
    }

    /// Carries a list on after Return, and ends it when Return follows an empty item. Nil when nothing changes.
    public static func continuingList(from old: String, to new: Edit) -> Edit? {
        let characters: [Character] = Array(new.text)
        let cursor: Int = new.selection.lowerBound
        guard new.selection.isEmpty, characters.count == old.count + 1, cursor > 0, cursor <= characters.count,
              characters[cursor - 1].isNewline else {
            return nil
        }
        var without: [Character] = characters
        without.remove(at: cursor - 1)
        guard without == Array(old) else {
            return nil
        }
        var start: Int = cursor - 1
        while start > 0, !characters[start - 1].isNewline {
            start -= 1
        }
        let line: String = String(characters[start..<(cursor - 1)])
        let indent: String = String(line.prefix { $0 == " " })
        let body: String = String(line.dropFirst(indent.count))
        guard let marker = marker(of: body) else {
            return nil
        }
        let next: String
        switch marker.kind {
        case .bullet: next = String(body.prefix(2))
        case .task: next = "- [ ] "
        case .numbered(let number): next = "\(number + 1). "
        default: return nil
        }
        if body.dropFirst(marker.length).allSatisfy({ $0.isWhitespace }) {
            let text: [Character] = Array(characters[..<start]) + Array(characters[cursor...])
            return Edit(text: String(text), selection: start..<start)
        }
        let added: String = indent + next
        let text: String = String(characters[..<cursor]) + added + String(characters[cursor...])
        return Edit(text: text, selection: (cursor + added.count)..<(cursor + added.count))
    }
}
