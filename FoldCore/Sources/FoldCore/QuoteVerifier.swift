import Foundation

/// Folded text plus, for every folded scalar, where it came from in the source.
private struct FoldedText {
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

/// Checks that a quote really is in a text.
public enum QuoteVerifier {
    /// The source's own wording of `quote`, or nil when it is absent or under 3 words.
    public static func find(_ quote: String, in text: String) -> String? {
        var needle: [Unicode.Scalar] = trimSpaces(FoldedText(quote).scalars)
        let haystack = FoldedText(text)
        if wordCount(needle) >= 3, let found = search(needle, in: haystack, source: text) {
            return found
        }
        // A quote is often handed over already wrapped in quotation marks.
        while let first = needle.first, first == "\"" || first == "'" {
            needle.removeFirst()
        }
        while let last = needle.last, last == "\"" || last == "'" {
            needle.removeLast()
        }
        needle = trimSpaces(needle)
        if wordCount(needle) < 3 {
            return nil
        }
        return search(needle, in: haystack, source: text)
    }

    private static func search(_ needle: [Unicode.Scalar], in haystack: FoldedText, source: String) -> String? {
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
            if start > 0 && isWordScalar(needle[0]) && isWordScalar(haystack.scalars[start - 1]) {
                continue
            }
            let after: Int = start + count
            if after < haystack.scalars.count && isWordScalar(needle[count - 1]) && isWordScalar(haystack.scalars[after]) {
                continue
            }
            let lower: String.Index = haystack.starts[start]
            let upper: String.Index = haystack.ends[after - 1]
            return String(String.UnicodeScalarView(source.unicodeScalars[lower..<upper]))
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
