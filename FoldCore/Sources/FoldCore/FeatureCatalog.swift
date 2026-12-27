import Foundation

/// Hide elements matching `scope` whose text matches `pattern`.
public struct TextRule: Codable, Hashable, Sendable {
    public let scope: String
    public let pattern: String

    public init(scope: String, pattern: String) {
        self.scope = scope
        self.pattern = pattern
    }
}

/// Block paths matching `pattern`, optionally sending the person elsewhere.
public struct PathRule: Codable, Hashable, Sendable {
    public let pattern: String
    public let redirectTo: String?

    public init(pattern: String, redirectTo: String?) {
        self.pattern = pattern
        self.redirectTo = redirectTo
    }
}

public struct SiteFeature: Identifiable, Decodable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let defaultBanned: Bool
    public let hide: [String]
    public let hideContaining: [TextRule]
    public let blockPaths: [PathRule]

    private enum CodingKeys: String, CodingKey {
        case id, name, detail, defaultBanned, hide, hideContaining, blockPaths
    }

    public init(id: String, name: String, detail: String, defaultBanned: Bool, hide: [String] = [],
                hideContaining: [TextRule] = [], blockPaths: [PathRule] = []) {
        self.id = id
        self.name = name
        self.detail = detail
        self.defaultBanned = defaultBanned
        self.hide = hide
        self.hideContaining = hideContaining
        self.blockPaths = blockPaths
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        detail = try values.decode(String.self, forKey: .detail)
        defaultBanned = try values.decode(Bool.self, forKey: .defaultBanned)
        hide = try values.decodeIfPresent([String].self, forKey: .hide) ?? []
        hideContaining = try values.decodeIfPresent([TextRule].self, forKey: .hideContaining) ?? []
        blockPaths = try values.decodeIfPresent([PathRule].self, forKey: .blockPaths) ?? []
    }
}

public struct Site: Identifiable, Decodable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let symbol: String
    public let hosts: [String]
    public let features: [SiteFeature]

    public init(id: String, name: String, symbol: String, hosts: [String], features: [SiteFeature]) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.hosts = hosts
        self.features = features
    }
}

public struct GlobalFeature: Identifiable, Decodable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let symbol: String
    public let defaultBanned: Bool

    public init(id: String, name: String, detail: String, symbol: String, defaultBanned: Bool) {
        self.id = id
        self.name = name
        self.detail = detail
        self.symbol = symbol
        self.defaultBanned = defaultBanned
    }
}

public struct FeatureCatalog: Decodable, Sendable {
    public let sites: [Site]
    public let global: [GlobalFeature]

    public init(sites: [Site], global: [GlobalFeature]) {
        self.sites = sites
        self.global = global
    }

    public static let shared: FeatureCatalog = FeatureCatalog.loadBundled()

    /// The site whose host list covers `host`, preferring the most specific entry.
    public func site(for host: String) -> Site? {
        let wanted: String = HostName.canonical(host)
        var best: Site? = nil
        var bestLength: Int = 0
        for site in sites {
            for entry in site.hosts {
                let domain: String = HostName.canonical(entry)
                if domain.count > bestLength && HostName.matches(wanted, domain: domain) {
                    best = site
                    bestLength = domain.count
                }
            }
        }
        return best
    }

    private static func loadBundled() -> FeatureCatalog {
        if let url = Bundle.module.url(forResource: "features", withExtension: "json") {
            do {
                let data: Data = try Data(contentsOf: url)
                return try JSONDecoder().decode(FeatureCatalog.self, from: data)
            } catch {
                assertionFailure("features.json could not be read: \(error)")
            }
        } else {
            assertionFailure("features.json is missing")
        }
        return FeatureCatalog(sites: [], global: [])
    }
}
