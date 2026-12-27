import Foundation
import Observation

/// Only what differs from the catalog's defaults is kept.
private struct FeatureSettings: Encodable {
    var overrides: [String: Bool]?
    var blockedHosts: [String]?
    var customRules: [CustomRule]?
    var delaysLoosening: Bool?
}

private struct LoadedSettings: Decodable, PartialRecords {
    var overrides: [String: Bool]?
    var blockedHosts: LossyList<String>?
    var customRules: LossyList<CustomRule>?
    var delaysLoosening: Bool?

    var dropped: Int {
        return (blockedHosts?.dropped ?? 0) + (customRules?.dropped ?? 0)
    }
}

@MainActor
@Observable
public final class FeatureStore {
    public let catalog: FeatureCatalog
    /// How long the UI waits before loosening a restriction.
    public nonisolated static let loosenDelay: TimeInterval = 20

    public private(set) var blockedHosts: [String] = []
    public private(set) var customRules: [CustomRule] = []
    /// Rules picked in private tabs. In memory only, and applied only to private tabs.
    public private(set) var temporaryRules: [CustomRule] = []
    /// In memory only.
    public private(set) var pausedHosts: Set<String> = []
    public private(set) var revision: Int = 0
    public private(set) var saveError: String?
    /// Set when loading the saved file went wrong.
    public private(set) var loadNotice: String?

    private var overrides: [String: Bool] = [:]
    private var delaysLooseningValue: Bool = true

    private let file: JSONFile
    private let blocked: String?
    private let patterns: [String: NSRegularExpression]

    public var delaysLoosening: Bool {
        get { return delaysLooseningValue }
        set {
            if newValue != delaysLooseningValue {
                delaysLooseningValue = newValue
                changed()
            }
        }
    }

    public init(fileURL: URL?, catalog: FeatureCatalog = .shared) {
        let file = JSONFile(url: fileURL)
        let loaded = file.load(LoadedSettings.self)
        var compiled: [String: NSRegularExpression] = [:]
        for site in catalog.sites {
            for feature in site.features {
                for rule in feature.blockPaths where compiled[rule.pattern] == nil {
                    compiled[rule.pattern] = try? NSRegularExpression(pattern: rule.pattern)
                }
            }
        }
        self.catalog = catalog
        self.file = file
        self.blocked = loaded.blocked
        self.patterns = compiled
        self.overrides = loaded.value?.overrides ?? [:]
        self.blockedHosts = loaded.value?.blockedHosts?.items ?? []
        self.customRules = loaded.value?.customRules?.items ?? []
        self.delaysLooseningValue = loaded.value?.delaysLoosening ?? true
        self.saveError = loaded.blocked
        self.loadNotice = loaded.notice
    }

    public func isBanned(_ featureID: String) -> Bool {
        return overrides[featureID] ?? defaultBanned(featureID)
    }

    public func setBanned(_ banned: Bool, featureID: String) {
        if banned == isBanned(featureID) {
            return
        }
        if banned == defaultBanned(featureID) {
            overrides[featureID] = nil
        } else {
            overrides[featureID] = banned
        }
        changed()
    }

    public func blockHost(_ host: String) {
        guard let name = HostName.fromUserInput(host), !blockedHosts.contains(name) else {
            return
        }
        blockedHosts.append(name)
        blockedHosts.sort()
        changed()
    }

    public func unblockHost(_ host: String) {
        guard let name = HostName.fromUserInput(host), blockedHosts.contains(name) else {
            return
        }
        blockedHosts.removeAll { $0 == name }
        changed()
    }

    public func addRule(selector: String, label: String, host: String) {
        let trimmed: String = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let name = HostName.fromUserInput(host) else {
            return
        }
        if customRules.contains(where: { $0.host == name && $0.selector == trimmed }) {
            return
        }
        customRules.append(CustomRule(host: name, selector: trimmed, label: label))
        changed()
    }

    public func addTemporaryRule(selector: String, label: String, host: String) {
        let trimmed: String = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let name = HostName.fromUserInput(host),
              !temporaryRules.contains(where: { $0.host == name && $0.selector == trimmed }) else {
            return
        }
        temporaryRules.append(CustomRule(host: name, selector: trimmed, label: label))
        revision += 1
    }

    public func clearTemporaryRules() {
        if temporaryRules.isEmpty {
            return
        }
        temporaryRules = []
        revision += 1
    }

    public func removeRule(_ id: UUID) {
        if temporaryRules.contains(where: { $0.id == id }) {
            temporaryRules.removeAll { $0.id == id }
            revision += 1
            return
        }
        guard customRules.contains(where: { $0.id == id }) else {
            return
        }
        customRules.removeAll { $0.id == id }
        changed()
    }

    /// Pausing turns off hiding, never blocking. It lasts until the app quits.
    public func setPaused(_ paused: Bool, host: String) {
        guard let name = HostName.fromUserInput(host), paused != pausedHosts.contains(name) else {
            return
        }
        if paused {
            pausedHosts.insert(name)
        } else {
            pausedHosts.remove(name)
        }
        revision += 1
    }

    /// On a paid article the person's own hide rules are left out, so nothing they picked can hide a paywall.
    public func config(for url: URL?, isPaid: Bool = false, isPrivate: Bool = false) -> RuleConfig {
        var config = RuleConfig(stopAutoplay: isBanned("global.autoplay"),
                                endInfiniteScroll: isBanned("global.infiniteScroll"),
                                cleanOverlays: isBanned("global.overlays"))
        guard let url = url, let host = HostName.webHost(of: url) else {
            return config
        }
        let paused: Bool = pausedHosts.contains { HostName.matches(host, domain: $0) }
        if let site = catalog.site(for: host) {
            for feature in site.features where isBanned(feature.id) {
                if !paused {
                    config.hide.append(contentsOf: feature.hide)
                    config.hideContaining.append(contentsOf: feature.hideContaining)
                }
                for rule in feature.blockPaths {
                    let allowed: Bool = redirectTarget(rule.redirectTo, from: url) != nil
                    config.blockPaths.append(RuleConfig.BlockedPath(id: feature.id, pattern: rule.pattern,
                                                                    redirectTo: allowed ? rule.redirectTo : nil))
                }
            }
        }
        if !paused && !isPaid {
            let rules: [CustomRule] = isPrivate ? customRules + temporaryRules : customRules
            for rule in rules where HostName.matches(host, domain: rule.host) {
                config.hide.append(rule.selector)
            }
        }
        return config
    }

    public func verdict(for url: URL) -> PageVerdict {
        guard let host = HostName.webHost(of: url) else {
            return .allow
        }
        if let entry = blockedEntry(for: host) {
            return .siteBlocked(host: entry)
        }
        guard let match = blockedFeature(for: url, host: host) else {
            return .allow
        }
        let target: URL? = redirectTarget(match.rule.redirectTo, from: url)
        return .featureBlocked(id: match.feature.id, name: match.feature.name, redirectTo: target)
    }

    /// The redirect resolved against the page's origin, or nil if it would itself be blocked.
    private func redirectTarget(_ path: String?, from url: URL) -> URL? {
        guard let path = path, let resolved = resolve(path, against: url),
              let host = HostName.webHost(of: resolved),
              blockedEntry(for: host) == nil,
              blockedFeature(for: resolved, host: host) == nil else {
            return nil
        }
        return resolved
    }

    private func defaultBanned(_ featureID: String) -> Bool {
        if let feature = catalog.global.first(where: { $0.id == featureID }) {
            return feature.defaultBanned
        }
        for site in catalog.sites {
            if let feature = site.features.first(where: { $0.id == featureID }) {
                return feature.defaultBanned
            }
        }
        return false
    }

    private func blockedEntry(for host: String) -> String? {
        return blockedHosts.first { HostName.matches(host, domain: $0) }
    }

    private func blockedFeature(for url: URL, host: String) -> (feature: SiteFeature, rule: PathRule)? {
        guard let site = catalog.site(for: host),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return nil
        }
        var path: String = components.percentEncodedPath
        if path.isEmpty {
            path = "/"
        }
        if let query = components.percentEncodedQuery, !query.isEmpty {
            path += "?" + query
        }
        let range = NSRange(location: 0, length: path.utf16.count)
        for feature in site.features where isBanned(feature.id) {
            for rule in feature.blockPaths {
                if let regex = patterns[rule.pattern], regex.firstMatch(in: path, options: [], range: range) != nil {
                    return (feature: feature, rule: rule)
                }
            }
        }
        return nil
    }

    private func resolve(_ path: String, against url: URL) -> URL? {
        guard var origin = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return nil
        }
        origin.user = nil
        origin.password = nil
        origin.percentEncodedPath = "/"
        origin.percentEncodedQuery = nil
        origin.fragment = nil
        guard let base = origin.url else {
            return nil
        }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    private func changed() {
        revision += 1
        if let blocked = blocked {
            saveError = blocked
            return
        }
        let settings = FeatureSettings(overrides: overrides, blockedHosts: blockedHosts,
                                       customRules: customRules, delaysLoosening: delaysLooseningValue)
        saveError = file.save(settings)
    }
}
