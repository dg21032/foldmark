import Foundation

public enum SearchEngine: String, CaseIterable, Codable, Sendable, Identifiable {
    case duckDuckGo, google, kagi, ecosia

    public var id: String {
        return rawValue
    }

    public var name: String {
        switch self {
        case .duckDuckGo: return "DuckDuckGo"
        case .google: return "Google"
        case .kagi: return "Kagi"
        case .ecosia: return "Ecosia"
        }
    }

    public func url(for query: String) -> URL {
        let base: String
        switch self {
        case .duckDuckGo: base = "https://duckduckgo.com/?q="
        case .google: base = "https://www.google.com/search?q="
        case .kagi: base = "https://kagi.com/search?q="
        case .ecosia: base = "https://www.ecosia.org/search?q="
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let encoded: String = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: base + encoded)!
    }
}

/// Decides whether typed text is an address or a search. Only http, https and about:blank are ever loaded.
public enum AddressParser {
    /// Endings that are far more often file names than domains.
    private static let fileExtensions: Set<String> = [
        "txt", "js", "md", "pdf", "py", "ts", "jsx", "tsx", "json", "swift", "html", "htm", "css",
        "png", "jpg", "jpeg", "gif", "doc", "docx", "csv", "zip", "exe", "rb", "cpp", "yml", "yaml", "xml", "log"
    ]

    public static func destination(for input: String, search: SearchEngine) -> URL? {
        let text: String = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return nil
        }
        if text.lowercased() == "about:blank" {
            return URL(string: "about:blank")
        }
        if let url = address(from: text) {
            return url
        }
        return search.url(for: text)
    }

    private static func address(from text: String) -> URL? {
        if text.contains(where: { $0.isWhitespace }) {
            return nil
        }
        let lower: String = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            guard let url = URL(string: text), let host = url.host, !host.isEmpty else {
                return nil
            }
            return url
        }

        let end: String.Index = text.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? text.endIndex
        let authority: String = String(text[..<end])
        let hasPath: Bool = end < text.endIndex
        if authority.contains("@") {
            return nil
        }

        var host: String = authority
        var port: String? = nil
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else {
                return nil
            }
            host = String(authority[authority.index(after: authority.startIndex)..<close])
            let rest: String = String(authority[authority.index(after: close)...])
            if !rest.isEmpty {
                if !rest.hasPrefix(":") {
                    return nil
                }
                port = String(rest.dropFirst())
            }
        } else if let colon = authority.firstIndex(of: ":") {
            host = String(authority[..<colon])
            port = String(authority[authority.index(after: colon)...])
        }
        if let port = port {
            guard port.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(port),
                  number > 0, number <= 65535 else {
                return nil
            }
        }

        if authority.hasPrefix("[") {
            let valid: Bool = host.contains(":") && host.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
            if !valid {
                return nil
            }
            let name: String = host.lowercased()
            let isLocal: Bool = name == "::1" || name.hasPrefix("fc") || name.hasPrefix("fd") || name.hasPrefix("fe80")
            return URL(string: (isLocal ? "http://" : "https://") + text)
        }

        var name: String = host.lowercased()
        if name.hasSuffix(".") {
            name.removeLast()
        }
        let labels: [String] = name.split(separator: ".", omittingEmptySubsequences: false).map { String($0) }
        for label in labels {
            if label.isEmpty || !label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) {
                return nil
            }
        }
        if name == "localhost" || name.hasSuffix(".localhost") {
            return URL(string: "http://" + text)
        }
        if let octets = ipv4(labels) {
            return URL(string: (isPrivate(octets) ? "http://" : "https://") + text)
        }
        if labels.count < 2 {
            return nil
        }
        let last: String = labels[labels.count - 1]
        let isPunycode: Bool = last.hasPrefix("xn--")
        if !isPunycode && (last.count < 2 || !last.allSatisfy({ $0.isLetter })) {
            return nil
        }
        let looksDeliberate: Bool = hasPath || port != nil || name.hasPrefix("www.")
        if !looksDeliberate && fileExtensions.contains(last) {
            return nil
        }
        return URL(string: "https://" + text)
    }

    private static func ipv4(_ labels: [String]) -> [Int]? {
        if labels.count != 4 {
            return nil
        }
        var result: [Int] = []
        for label in labels {
            guard label.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(label), value <= 255 else {
                return nil
            }
            result.append(value)
        }
        return result
    }

    private static func isPrivate(_ octets: [Int]) -> Bool {
        let first: Int = octets[0]
        let second: Int = octets[1]
        if first == 10 || first == 127 || first == 0 {
            return true
        }
        if first == 192 && second == 168 {
            return true
        }
        if first == 169 && second == 254 {
            return true
        }
        return first == 172 && second >= 16 && second <= 31
    }
}
