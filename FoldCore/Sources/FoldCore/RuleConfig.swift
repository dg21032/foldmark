import Foundation

/// A selector the person chose to hide on one host.
public struct CustomRule: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let host: String
    public let selector: String
    public let label: String

    public init(id: UUID = UUID(), host: String, selector: String, label: String) {
        self.id = id
        self.host = host
        self.selector = selector
        self.label = label
    }
}

/// The configuration handed to the page script.
public struct RuleConfig: Codable, Hashable, Sendable {
    public struct BlockedPath: Codable, Hashable, Sendable {
        public var id: String
        public var pattern: String
        public var redirectTo: String?

        private enum CodingKeys: String, CodingKey {
            case id, pattern, redirectTo
        }

        public init(id: String, pattern: String, redirectTo: String?) {
            self.id = id
            self.pattern = pattern
            self.redirectTo = redirectTo
        }

        /// `redirectTo` is written as null, not left out.
        public func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(id, forKey: .id)
            try values.encode(pattern, forKey: .pattern)
            try values.encode(redirectTo, forKey: .redirectTo)
        }
    }

    public var hide: [String]
    public var hideContaining: [TextRule]
    public var blockPaths: [BlockedPath]
    public var stopAutoplay: Bool
    public var endInfiniteScroll: Bool
    public var cleanOverlays: Bool

    public init(hide: [String] = [], hideContaining: [TextRule] = [], blockPaths: [BlockedPath] = [],
                stopAutoplay: Bool = false, endInfiniteScroll: Bool = false, cleanOverlays: Bool = false) {
        self.hide = hide
        self.hideContaining = hideContaining
        self.blockPaths = blockPaths
        self.stopAutoplay = stopAutoplay
        self.endInfiniteScroll = endInfiniteScroll
        self.cleanOverlays = cleanOverlays
    }

    /// Stable JSON that is safe to place inside a script.
    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else {
            return "{}"
        }
        let raw: String = String(decoding: data, as: UTF8.self)
        var result: String = ""
        // Scalar by scalar, so a following combining mark can't hide a character.
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x3C: result += "\\u003c"
            case 0x3E: result += "\\u003e"
            case 0x26: result += "\\u0026"
            case 0x2028: result += "\\u2028"
            case 0x2029: result += "\\u2029"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

public enum PageVerdict: Hashable, Sendable {
    case allow
    case siteBlocked(host: String)
    case featureBlocked(id: String, name: String, redirectTo: URL?)
}
