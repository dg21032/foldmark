import Foundation

/// The reader mode page. `article.html` is sanitised by the page script; the policy still blocks scripts.
public enum ReaderDocument {
    private static let policy: String =
        "default-src 'none'; img-src https: data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"

    private static let style: String = """
    :root { color-scheme: light dark; --paper: #fbf9f4; --ink: #1d1c1a; --soft: #66625a; --link: #1f3a6e; --rule: #e2ddd1; }
    @media (prefers-color-scheme: dark) {
      :root { --paper: #171614; --ink: #e9e5dc; --soft: #a39e93; --link: #a9c1ee; --rule: #34322d; }
    }
    html { font: -apple-system-body; -webkit-text-size-adjust: 100%; }
    body { margin: 0 auto; max-width: 42rem; padding: 1.5rem 1.25rem 4rem; line-height: 1.6;
      background: var(--paper); color: var(--ink); overflow-wrap: break-word; }
    h1, h2, h3, h4 { font-family: ui-serif, "New York", Georgia, serif; line-height: 1.25; }
    h1 { font-size: 1.9rem; margin: 0 0 0.5rem; }
    .meta { color: var(--soft); font-size: 0.9rem; border-bottom: 1px solid var(--rule);
      padding-bottom: 1rem; margin-bottom: 1.5rem; }
    a { color: var(--link); }
    img, video, svg { max-width: 100%; height: auto; }
    pre { overflow-x: auto; }
    table { display: block; overflow-x: auto; border-collapse: collapse; }
    blockquote { margin: 1rem 0; padding-left: 1rem; border-left: 3px solid var(--rule); color: var(--soft); }
    figure { margin: 1.5rem 0; }
    figcaption { color: var(--soft); font-size: 0.85rem; }
    """

    public static func html(for article: Article) -> String {
        let lang: String = article.lang.isEmpty ? "" : " lang=\"" + escape(article.lang) + "\""
        let meta: [String] = [article.byline, article.siteName].filter { !$0.isEmpty }
        let metaLine: String = meta.isEmpty ? "" : "<p class=\"meta\">" + escape(meta.joined(separator: " · ")) + "</p>"
        var lines: [String] = []
        lines.append("<!DOCTYPE html>")
        lines.append("<html" + lang + ">")
        lines.append("<head>")
        lines.append("<meta http-equiv=\"Content-Security-Policy\" content=\"" + policy + "\">")
        lines.append("<meta charset=\"utf-8\">")
        lines.append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">")
        lines.append("<title>" + escape(article.title) + "</title>")
        lines.append("<style>" + style + "</style>")
        lines.append("</head>")
        lines.append("<body>")
        lines.append("<h1>" + escape(article.title) + "</h1>")
        lines.append(metaLine)
        lines.append("<article>" + article.html + "</article>")
        lines.append("</body>")
        lines.append("</html>")
        return lines.joined(separator: "\n")
    }

    private static func escape(_ text: String) -> String {
        var result: String = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
