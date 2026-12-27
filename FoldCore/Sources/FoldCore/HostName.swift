import Foundation

/// Shared host normalisation for page keys, blocking and site matching.
public enum HostName {
    private static let mobilePrefixes: [String] = ["m.", "mobile.", "amp."]

    /// Mobile-style prefixes are only an alias on these. Elsewhere `m.` can be somebody else's site.
    private static let aliasedHosts: Set<String> = Set(FeatureCatalog.shared.sites.flatMap { $0.hosts })

    /// Lowercases, drops a trailing dot and `www.` (and, for catalog sites, mobile-style prefixes),
    /// and treats twitter.com as x.com. For matching; show people the real host.
    public static func canonical(_ host: String) -> String {
        var result: String = host.lowercased()
        while result.hasSuffix(".") {
            result.removeLast()
        }
        var stripped: Bool = true
        while stripped {
            stripped = false
            if result.hasPrefix("www.") {
                let rest: String = String(result.dropFirst(4))
                if rest.contains(".") {
                    result = rest
                    stripped = true
                }
            }
            for prefix in mobilePrefixes where result.hasPrefix(prefix) {
                let rest: String = String(result.dropFirst(prefix.count))
                if aliasedHosts.contains(rest) {
                    result = rest
                    stripped = true
                    break
                }
            }
        }
        if result == "twitter.com" {
            return "x.com"
        }
        if result.hasSuffix(".twitter.com") {
            return String(result.dropLast("twitter.com".count)) + "x.com"
        }
        return result
    }

    /// Accepts a host or a pasted address. Returns nil when there is no usable host.
    static func fromUserInput(_ input: String) -> String? {
        var text: String = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: "://") {
            text = String(text[range.upperBound...])
        }
        if let end = text.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
            text = String(text[..<end])
        }
        if let at = text.lastIndex(of: "@") {
            text = String(text[text.index(after: at)...])
        }
        let colons: Int = text.filter { $0 == ":" }.count
        if colons == 1, let colon = text.firstIndex(of: ":") {
            text = String(text[..<colon])
        }
        let host: String = canonical(text)
        if host.isEmpty || host.contains(where: { $0.isWhitespace }) {
            return nil
        }
        return host
    }

    /// True when `host` is `domain` or one of its subdomains. Both must be canonical.
    public static func matches(_ host: String, domain: String) -> Bool {
        return host == domain || host.hasSuffix("." + domain)
    }

    /// The canonical host of an http(s) URL.
    public static func webHost(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        guard let host = URLComponents(url: url, resolvingAgainstBaseURL: true)?.host, !host.isEmpty else {
            return nil
        }
        let result: String = canonical(host)
        return result.isEmpty ? nil : result
    }
}
