import Foundation

/// A branch of the notebook: a site, a topic within it, or a folder.
public struct NoteGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// Titles from the site down to this group, without the site. Folders have theirs from the top.
    public let path: [String]
    /// Set for sites and the topics in them.
    public let site: String?
    public let folderID: UUID?
    public let groups: [NoteGroup]
    public let pages: [NotedPage]

    public var count: Int {
        return pages.count + groups.reduce(0) { $0 + $1.count }
    }

    /// Every page here and below, each with the path of the group it is in.
    public var placed: [(page: NotedPage, path: [String])] {
        return pages.map { (page: $0, path: path) } + groups.flatMap { $0.placed }
    }

    /// This group and all below it.
    public var all: [NoteGroup] {
        return [self] + groups.flatMap { $0.all }
    }

    /// The site a page belongs to. Wikipedia is one site in every language.
    public static func siteKey(of page: NotedPage) -> String {
        let host: String = String(page.key.value.prefix { $0 != "/" && $0 != "?" })
        for shared in ["wikipedia.org", "wiktionary.org"] where HostName.matches(host, domain: shared) {
            return shared
        }
        return host
    }

    private static func siteTitle(_ key: String) -> String {
        switch key {
        case "wikipedia.org": return "Wikipedia"
        case "wiktionary.org": return "Wiktionary"
        default: return key
        }
    }

    static func sites(of pages: [NotedPage], names: [String: [String: String]], record: (PageKey) -> PageRecord) -> (groups: [NoteGroup], loose: [NotedPage]) {
        var bySite: [String: [NotedPage]] = [:]
        for page in pages {
            bySite[siteKey(of: page), default: []].append(page)
        }
        var groups: [NoteGroup] = []
        var loose: Set<String> = []
        for (site, items) in bySite {
            let records: [String: PageRecord] = Dictionary(items.map { ($0.id, record($0.key)) }, uniquingKeysWith: { first, _ in first })
            if items.count == 1, records[items[0].id]?.groupPath?.isEmpty ?? true {
                loose.insert(items[0].id)
                continue
            }
            let root = TopicTree(items, records: records, names: names[site] ?? [:]).root
            groups.append(root.group(id: site, title: siteTitle(site), path: [], site: site))
        }
        groups.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return (groups, pages.filter { loose.contains($0.id) })
    }
}

/// How topics are told apart, and what people call them.
struct TopicNames {
    /// New titles by the key of the topic they were given to.
    var renamed: [String: String]

    /// "Birds" and "Bird" are one topic, and so are a topic's old and new name.
    func key(_ title: String) -> String {
        let plain: String = TopicNames.plainKey(title)
        return renamed.first { TopicNames.plainKey($0.value) == plain }?.key ?? plain
    }

    static func plainKey(_ title: String) -> String {
        let folded: String = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if folded.count > 3, folded.hasSuffix("s"), !folded.hasSuffix("ss") {
            return String(folded.dropLast())
        }
        return folded
    }
}

/// Works out the topics of one site from what its pages say about themselves. The same pages always give the same tree.
private struct TopicTree {
    final class Node {
        let title: String
        /// Someone put a page here, so it stays however few pages it has.
        var isKept: Bool = false
        var children: [String: Node] = [:]
        var pages: [NotedPage] = []

        init(_ title: String) {
            self.title = title
        }

        var count: Int {
            return pages.count + children.values.reduce(0) { $0 + $1.count }
        }

        func descend(_ path: [String], _ names: TopicNames, keep: Bool = false) -> Node {
            var node: Node = self
            for title in path {
                let key: String = names.key(title)
                let next: Node = node.children[key] ?? Node(names.renamed[key] ?? title)
                next.isKept = next.isKept || keep
                node.children[key] = next
                node = next
            }
            return node
        }

        /// Drops groups of one page, then steps that lead to a single other group.
        func prune(isRoot: Bool = true) {
            for (key, child) in children {
                if child.count < 2 && !child.isKept && !child.keepsAnything {
                    pages += child.allPages
                    children[key] = nil
                } else {
                    child.prune(isRoot: false)
                }
            }
            for (key, child) in children where !child.isKept && child.pages.isEmpty && child.children.count == 1 {
                if let (innerKey, inner) = child.children.first, children[innerKey] == nil || innerKey == key {
                    children[key] = nil
                    children[innerKey] = inner
                }
            }
        }

        var keepsAnything: Bool {
            return isKept || children.values.contains { $0.keepsAnything }
        }

        var allPages: [NotedPage] {
            return pages + children.values.flatMap { $0.allPages }
        }

        func group(id: String, title: String, path: [String], site: String) -> NoteGroup {
            let below: [NoteGroup] = children.sorted { $0.key < $1.key }.map { (key: String, node: Node) in
                node.group(id: id + "/" + key, title: node.title, path: path + [node.title], site: site)
            }
            let sorted: [NotedPage] = pages.sorted {
                $0.updatedAt == $1.updatedAt ? $0.id < $1.id : $0.updatedAt > $1.updatedAt
            }
            return NoteGroup(id: id, title: title, path: path, site: site, folderID: nil, groups: below, pages: sorted)
        }
    }

    let root = Node("")
    private let names: TopicNames

    init(_ pages: [NotedPage], records: [String: PageRecord], names renamed: [String: String]) {
        self.names = TopicNames(renamed: renamed)
        var labelled: [NotedPage] = []
        let ordered: [NotedPage] = pages.sorted { $0.id < $1.id }
        for page in ordered {
            if let path = records[page.id]?.groupPath {
                root.descend(path, names, keep: true).pages.append(page)
            }
        }
        for page in ordered where records[page.id]?.groupPath == nil {
            let record: PageRecord? = records[page.id]
            if let path = record?.topics?.path, !path.isEmpty {
                // A group someone made on top takes in what belongs to it, however deep the page puts that.
                let start: Int = path.firstIndex { root.children[names.key($0)]?.isKept ?? false } ?? 0
                root.descend(Array(path[start...]), names).pages.append(page)
            } else if let labels = record?.topics?.labels, !labels.isEmpty {
                labelled.append(page)
            } else {
                root.descend(TopicTree.addressPath(page.url), names).pages.append(page)
            }
        }
        place(labelled, records: records)
        root.prune()
    }

    /// Pages with categories go under a topic that is already there, or else into groups by the categories they share.
    private func place(_ pages: [NotedPage], records: [String: PageRecord]) {
        var existing: [(key: String, depth: Int, node: Node)] = []
        func collect(_ node: Node, _ depth: Int) {
            for (key, child) in node.children.sorted(by: { $0.key < $1.key }) {
                existing.append((key, depth, child))
                collect(child, depth + 1)
            }
        }
        collect(root, 1)
        existing.sort { $0.depth == $1.depth ? $0.key < $1.key : $0.depth > $1.depth }

        struct Label {
            var title: String
            var pages: Set<String> = []
            /// How many pages have it as a category of its own, and not only as the last word of one.
            var direct: Int = 0
        }
        var shared: [String: Label] = [:]
        var keys: [String: Set<String>] = [:]
        var rest: [NotedPage] = []
        for page in pages {
            let found: [(title: String, isDirect: Bool)] = (records[page.id]?.topics?.labels ?? []).flatMap { TopicTree.names(in: $0) }
            let mine: Set<String> = Set(found.map { names.key($0.title) })
            if let home = existing.first(where: { mine.contains($0.key) }) {
                home.node.pages.append(page)
                continue
            }
            rest.append(page)
            keys[page.id] = mine
            for key in mine.sorted() {
                let own: [(title: String, isDirect: Bool)] = found.filter { names.key($0.title) == key }
                var label: Label = shared[key] ?? Label(title: own[0].title)
                label.pages.insert(page.id)
                label.direct += own.contains { $0.isDirect } ? 1 : 0
                shared[key] = label
            }
        }
        // The most shared first, so broad topics end up above narrow ones.
        let ranked: [(key: String, value: Label)] = shared.filter { $0.value.pages.count > 1 }.sorted { (a, b) in
            if a.value.pages.count != b.value.pages.count { return a.value.pages.count > b.value.pages.count }
            if a.value.direct != b.value.direct { return a.value.direct > b.value.direct }
            let words: (Int, Int) = (a.key.split(separator: " ").count, b.key.split(separator: " ").count)
            return words.0 == words.1 ? a.key < b.key : words.0 < words.1
        }
        // Categories on exactly the same pages say the same thing, so the first speaks for them.
        var seen: Set<Set<String>> = []
        let topics: [(key: String, value: Label)] = ranked.filter { seen.insert($0.value.pages).inserted }
        for page in rest {
            let path: [String] = topics.filter { keys[page.id]?.contains($0.key) ?? false }.prefix(3).map { $0.value.title }
            root.descend(path, names).pages.append(page)
        }
    }

    private static let joints: [String] = [
        " of ", " in ", " by ", " from ", " with ", " for ", " on ", " at ", " that ", " described ", " established ",
        " introduced ", " released ", " invented ", " created ", " written ", " developed ", " based ", " using "
    ]

    /// "Birds described in 1769" is about birds, and "Yeast breads" about yeast breads and about breads.
    static func names(in category: String) -> [(title: String, isDirect: Bool)] {
        // The space lets a joint match at the end, where an earlier cut may have left one.
        var base: String = category + " "
        for joint in joints {
            if let range = base.range(of: joint) {
                base = String(base[..<range.lowerBound]) + " "
            }
        }
        var words: [String] = base.split(separator: " ").map { String($0) }
        while let first = words.first, first.contains(where: { $0.isNumber }) {
            words.removeFirst()
        }
        guard let last = words.last, last.count > 2 else {
            return []
        }
        let whole: String = capitalized(words.joined(separator: " "))
        return words.count == 1 ? [(whole, true)] : [(whole, true), (capitalized(last), false)]
    }

    private static func capitalized(_ text: String) -> String {
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static let plumbing: Set<String> = [
        "wiki", "article", "articles", "story", "stories", "post", "posts", "page", "pages", "index", "amp", "content", "item", "items", "a", "p"
    ]

    /// The folders in an address, without dates, numbers and languages: /news/2026/uk/some-story is News, Uk.
    static func addressPath(_ url: URL) -> [String] {
        let parts: [String] = url.pathComponents.filter { $0 != "/" }.dropLast().map { String($0) }
        let kept: [String] = parts.compactMap { (part: String) -> String? in
            let name: String = part.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: .whitespaces)
            let lower: String = name.lowercased()
            let letters: Int = name.filter { $0.isLetter }.count
            let isLanguage: Bool = lower.count == 2 && lower != "uk" && lower != "us" || lower.count == 5 && part.dropFirst(2).first.map { $0 == "-" || $0 == "_" } == true
            guard letters > 1, letters * 2 > name.count, name.count <= 30, !isLanguage, !plumbing.contains(lower) else {
                return nil
            }
            return capitalized(name)
        }
        return Array(kept.prefix(4))
    }
}
