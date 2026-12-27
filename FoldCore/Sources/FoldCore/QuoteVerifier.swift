import Foundation

/// Folded text plus, for every folded scalar, where it came from in the source.
private struct FoldedText: Sendable {
    var scalars: [Unicode.Scalar] = []
    var starts: [String.Index] = []
    var ends: [String.Index] = []

    init(_ text: String) {
        let source = text.unicodeScalars
        var index: String.Index = source.startIndex
        while index < source.endIndex {
            let next: String.Index = source.index(after: index)
            let scalar: Unicode.Scalar = source[index]
            if scalar.properties.isWhitespace {
                if let last = scalars.last, last == " " {
                    ends[ends.count - 1] = next
                } else {
                    append(" ", from: index, to: next)
                }
            } else {
                for folded in FoldedText.fold(scalar).unicodeScalars {
                    append(folded, from: index, to: next)
                }
            }
            index = next
        }
    }

    private mutating func append(_ scalar: Unicode.Scalar, from start: String.Index, to end: String.Index) {
        scalars.append(scalar)
        starts.append(start)
        ends.append(end)
    }

    private static func fold(_ scalar: Unicode.Scalar) -> String {
        switch scalar.value {
        case 0x00AD, 0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF:
            return ""
        case 0x2018, 0x2019, 0x201A, 0x201B, 0x2032:
            return "'"
        case 0x201C, 0x201D, 0x201E, 0x201F, 0x2033, 0x00AB, 0x00BB:
            return "\""
        case 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015, 0x2212:
            return "-"
        case 0x2026:
            return "..."
        default:
            return String(scalar).decomposedStringWithCanonicalMapping.lowercased()
        }
    }
}

/// A text folded once, for checking many quotes against it.
public struct QuoteIndex: Sendable {
    private let text: String
    private let folded: FoldedText

    public init(_ text: String) {
        self.text = text
        self.folded = FoldedText(text)
    }

    /// The source's own wording of `quote`, or nil when it is absent or too short:
    /// under 3 words, or under 8 letters in a script written without spaces.
    public func find(_ quote: String) -> String? {
        var needle: [Unicode.Scalar] = QuoteIndex.trimSpaces(FoldedText(quote).scalars)
        if QuoteIndex.isLongEnough(needle), let found = search(needle) {
            return found
        }
        // A quote is often handed over already wrapped in quotation marks.
        while let first = needle.first, first == "\"" || first == "'" {
            needle.removeFirst()
        }
        while let last = needle.last, last == "\"" || last == "'" {
            needle.removeLast()
        }
        needle = QuoteIndex.trimSpaces(needle)
        if !QuoteIndex.isLongEnough(needle) {
            return nil
        }
        return search(needle)
    }

    private static func isLongEnough(_ needle: [Unicode.Scalar]) -> Bool {
        var letters: Int = 0
        for scalar in needle where isSpaceless(scalar) {
            switch scalar.properties.generalCategory {
            case .otherLetter, .modifierLetter: letters += 1
            default: break
            }
        }
        return letters >= 8 || wordCount(needle) >= 3
    }

    /// Thai, Lao, Myanmar, Khmer, kana and Han.
    private static func isSpaceless(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF,
             0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x3FFFF:
            return true
        default:
            return false
        }
    }

    /// True when two neighbouring scalars are parts of one word.
    private static func joins(_ a: Unicode.Scalar, _ b: Unicode.Scalar) -> Bool {
        return isWordScalar(a) && isWordScalar(b) && !isSpaceless(a) && !isSpaceless(b)
    }

    private func search(_ needle: [Unicode.Scalar]) -> String? {
        let haystack: FoldedText = folded
        let count: Int = needle.count
        if count == 0 || haystack.scalars.count < count {
            return nil
        }
        for start in 0...(haystack.scalars.count - count) {
            var offset: Int = 0
            while offset < count && haystack.scalars[start + offset] == needle[offset] {
                offset += 1
            }
            if offset < count {
                continue
            }
            // Don't match from or to the middle of a word.
            if start > 0 && QuoteIndex.joins(haystack.scalars[start - 1], needle[0]) {
                continue
            }
            let after: Int = start + count
            if after < haystack.scalars.count && QuoteIndex.joins(needle[count - 1], haystack.scalars[after]) {
                continue
            }
            let lower: String.Index = haystack.starts[start]
            let upper: String.Index = haystack.ends[after - 1]
            return String(String.UnicodeScalarView(text.unicodeScalars[lower..<upper]))
        }
        return nil
    }

    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
            return true
        }
        switch scalar.properties.generalCategory {
        case .nonspacingMark: return true
        default: return false
        }
    }

    private static func trimSpaces(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var result: [Unicode.Scalar] = scalars
        while let first = result.first, first == " " {
            result.removeFirst()
        }
        while let last = result.last, last == " " {
            result.removeLast()
        }
        return result
    }

    private static func wordCount(_ scalars: [Unicode.Scalar]) -> Int {
        var count: Int = 0
        var inWord: Bool = false
        for scalar in scalars {
            if scalar == " " {
                inWord = false
            } else if !inWord && isWordScalar(scalar) {
                inWord = true
                count += 1
            }
        }
        return count
    }
}

/// Checks that a quote really is in a text.
public enum QuoteVerifier {
    public static func find(_ quote: String, in text: String) -> String? {
        return QuoteIndex(text).find(quote)
    }
}
