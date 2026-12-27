import Foundation

/// A stretch of text and what separates it from the one before.
private struct Piece {
    let text: String
    let joiner: String
}

/// Cuts text into chunks by paragraph, then sentence, then word, then character. Only whitespace is dropped.
public enum TextChunker {
    public static func chunks(_ text: String, maxCharacters: Int) -> [String] {
        let limit: Int = max(1, maxCharacters)
        var pieces: [Piece] = []
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: { $0.isNewline }) {
            let paragraph: String = trim(String(line))
            if paragraph.isEmpty {
                continue
            }
            if paragraph.count <= limit {
                pieces.append(Piece(text: paragraph, joiner: "\n\n"))
                continue
            }
            var joiner: String = "\n\n"
            for sentence in sentences(paragraph) {
                if sentence.count <= limit {
                    pieces.append(Piece(text: sentence, joiner: joiner))
                    joiner = " "
                    continue
                }
                for word in sentence.split(whereSeparator: { isBlank($0) }) {
                    var rest: Substring = word
                    while !rest.isEmpty {
                        pieces.append(Piece(text: String(rest.prefix(limit)), joiner: joiner))
                        rest = rest.dropFirst(limit)
                        joiner = rest.isEmpty ? " " : ""
                    }
                }
            }
        }

        var result: [String] = []
        var current: String = ""
        var length: Int = 0
        for piece in pieces {
            let added: Int = piece.joiner.count + piece.text.count
            if current.isEmpty {
                current = piece.text
                length = piece.text.count
            } else if length + added <= limit {
                current += piece.joiner + piece.text
                length += added
            } else {
                result.append(current)
                current = piece.text
                length = piece.text.count
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    private static func isBlank(_ character: Character) -> Bool {
        return character.unicodeScalars.allSatisfy { $0.properties.isWhitespace }
    }

    private static func trim(_ text: String) -> String {
        var slice: Substring = Substring(text)
        while let first = slice.first, isBlank(first) {
            slice = slice.dropFirst()
        }
        while let last = slice.last, isBlank(last) {
            slice = slice.dropLast()
        }
        return String(slice)
    }

    private static func sentences(_ paragraph: String) -> [String] {
        let characters: [Character] = Array(paragraph)
        let western: Set<Character> = [".", "!", "?", "…"]
        let eastern: Set<Character> = ["。", "！", "？"]
        let closers: Set<Character> = ["\"", "'", ")", "]", "”", "’", "»", "」", "』"]
        var result: [String] = []
        var current: String = ""
        var index: Int = 0
        while index < characters.count {
            let character: Character = characters[index]
            current.append(character)
            index += 1
            if !western.contains(character) && !eastern.contains(character) {
                continue
            }
            while index < characters.count && closers.contains(characters[index]) {
                current.append(characters[index])
                index += 1
            }
            if eastern.contains(character) || index >= characters.count || isBlank(characters[index]) {
                let sentence: String = trim(current)
                if !sentence.isEmpty {
                    result.append(sentence)
                }
                current = ""
            }
        }
        let tail: String = trim(current)
        if !tail.isEmpty {
            result.append(tail)
        }
        return result
    }
}
