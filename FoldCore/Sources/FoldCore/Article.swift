import Foundation

/// What the page script extracted from a page.
public struct Article: Codable, Hashable, Sendable {
    public enum Access: String, Codable, Hashable, Sendable {
        case free, paid, unknown
    }

    public var url: String
    public var title: String
    public var byline: String
    public var siteName: String
    public var lang: String
    public var excerpt: String
    public var text: String
    public var html: String
    public var wordCount: Int
    public var isArticle: Bool
    public var access: Access

    private enum CodingKeys: String, CodingKey {
        case url, title, byline, siteName, lang, excerpt, text, html, wordCount, isArticle, access
    }

    public init(url: String, title: String, byline: String = "", siteName: String = "", lang: String = "",
                excerpt: String = "", text: String, html: String = "", wordCount: Int = 0,
                isArticle: Bool = true, access: Access = .unknown) {
        self.url = url
        self.title = title
        self.byline = byline
        self.siteName = siteName
        self.lang = lang
        self.excerpt = excerpt
        self.text = text
        self.html = html
        self.wordCount = wordCount
        self.isArticle = isArticle
        self.access = access
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        url = try values.decode(String.self, forKey: .url)
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        byline = try values.decodeIfPresent(String.self, forKey: .byline) ?? ""
        siteName = try values.decodeIfPresent(String.self, forKey: .siteName) ?? ""
        lang = try values.decodeIfPresent(String.self, forKey: .lang) ?? ""
        excerpt = try values.decodeIfPresent(String.self, forKey: .excerpt) ?? ""
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        html = try values.decodeIfPresent(String.self, forKey: .html) ?? ""
        wordCount = try values.decodeIfPresent(Int.self, forKey: .wordCount) ?? 0
        isArticle = try values.decodeIfPresent(Bool.self, forKey: .isArticle) ?? false
        let raw: String = try values.decodeIfPresent(String.self, forKey: .access) ?? ""
        access = Access(rawValue: raw) ?? .unknown
    }
}
