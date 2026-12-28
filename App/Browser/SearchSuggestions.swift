import FoldCore
import Foundation

/// Search terms from the engine the person chose, in the shared `[query, [suggestions]]` format.
enum SearchSuggestions {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 4
        return URLSession(configuration: configuration)
    }()

    static func fetch(_ query: String, engine: SearchEngine) async -> [String] {
        guard let url = address(query, engine: engine),
              let (data, _) = try? await session.data(from: url), data.count < 100_000,
              let reply = try? JSONSerialization.jsonObject(with: data) as? [Any], reply.count > 1 else { return [] }
        return reply[1] as? [String] ?? []
    }

    private static func address(_ query: String, engine: SearchEngine) -> URL? {
        let base: String
        var items = [URLQueryItem(name: "q", value: query)]
        switch engine {
        case .duckDuckGo:
            base = "https://duckduckgo.com/ac/"
            items.append(URLQueryItem(name: "type", value: "list"))
        case .google:
            base = "https://suggestqueries.google.com/complete/search"
            items.append(URLQueryItem(name: "client", value: "firefox"))
        case .kagi:
            base = "https://kagi.com/api/autosuggest"
        case .ecosia:
            base = "https://ac.ecosia.org/autocomplete"
            items.append(URLQueryItem(name: "type", value: "list"))
        }
        var parts = URLComponents(string: base)
        parts?.queryItems = items
        return parts?.url
    }
}

extension SearchSuggestions {
    /// Addresses with credentials and things that look like passwords stay on the phone.
    static func isSafeToSend(_ text: String) -> Bool {
        if text.contains("@") || text.contains("://") { return false }
        if text.contains(where: { $0.isWhitespace }) { return true }
        let digits = text.contains { $0.isNumber }
        let symbols = text.contains { !$0.isLetter && !$0.isNumber && !"-'.+#".contains($0) }
        let mixedCase = text.contains { $0.isUppercase } && text.contains { $0.isLowercase }
        return text.count < 8 || !((digits && (symbols || mixedCase)) || (symbols && mixedCase) || text.count > 40)
    }
}

extension SearchEngine {
    /// The words searched for, when `url` is a results page of one of the engines.
    static func terms(in url: URL) -> String? {
        guard let host = url.host?.lowercased(), url.scheme?.lowercased() == "https" else { return nil }
        let isResults: Bool
        switch host {
        case "duckduckgo.com": isResults = url.path == "/" || url.path.isEmpty
        case "www.google.com", "kagi.com", "www.ecosia.org": isResults = url.path == "/search"
        default: isResults = false
        }
        guard isResults else { return nil }
        // "+" is a space, but only before decoding: "%2B" is a real plus, as in C++.
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQueryItems
        guard let raw = items?.first(where: { $0.name == "q" })?.value,
              let words = raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding else { return nil }
        return words.isEmpty ? nil : words
    }
}
