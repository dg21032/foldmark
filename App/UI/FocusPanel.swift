import FoldCore
import SwiftUI

struct FocusPanel: View {
    @Environment(AppModel.self) private var model
    let tab: BrowserTab

    init(tab: BrowserTab) {
        self.tab = tab
    }

    /// The real host, as shown. Blocking and pausing apply to exactly this.
    private var host: String? {
        guard let url = tab.url, HostName.webHost(of: url) != nil else { return nil }
        return url.shownHost
    }

    /// The form the feature store matches against.
    private var matchHost: String? {
        tab.url.flatMap { HostName.webHost(of: $0) }
    }

    private var paid: Bool { tab.article?.access == .paid }

    var body: some View {
        List {
            if let host {
                siteSection(host)
                customSection(host)
                actionSection(host)
            }
            if host != nil && !paid && tab.verdict == .allow { CleanUpSection(tab: tab) }
            globalSection
        }
        .scrollContentBackground(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focusPanel")
    }

    @ViewBuilder private func siteSection(_ host: String) -> some View {
        if let site = model.features.catalog.site(for: host) {
            Section {
                ForEach(site.features) { feature in
                    FeatureToggle(id: feature.id, name: feature.name, detail: feature.detail)
                }
            } header: {
                Text(site.name)
            } footer: {
                Text("Switch something off to block it.")
            }
        }
    }

    private var globalSection: some View {
        Section("Every site") {
            ForEach(model.features.catalog.global) { feature in
                FeatureToggle(id: feature.id, name: feature.name, detail: feature.detail)
            }
        }
    }

    private func rules(for host: String) -> [CustomRule] {
        let temporary = tab.isPrivate ? model.features.temporaryRules : []
        let match = matchHost ?? host
        return (model.features.customRules + temporary).filter { HostName.matches(match, domain: $0.host) }
    }

    @ViewBuilder private func customSection(_ host: String) -> some View {
        let found = rules(for: host)
        if !found.isEmpty {
            Section("Hidden by you") {
                ForEach(found) { rule in
                    HStack {
                        Text(rule.label.isEmpty ? rule.selector : rule.label).lineLimit(2)
                        Spacer()
                        LooseningButton(title: "Remove", key: "rule-\(rule.id)") { [features = model.features] in
                            features.removeRule(rule.id)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private func actionSection(_ host: String) -> some View {
        let match = matchHost ?? host
        let blocked = model.features.blockedHosts.first { HostName.matches(match, domain: $0) }
        let paused = model.features.pausedHosts.first { HostName.matches(match, domain: $0) }
        return Section {
            Button("Hide something on this page", systemImage: "hand.tap") { pick() }
                .disabled(tab.verdict != .allow || tab.error != nil || paid)
            if let blocked {
                LooseningButton(title: "Unblock this site", symbol: "lock.open", key: "host-\(blocked)") { [features = model.features] in
                    features.unblockHost(blocked)
                }
            } else {
                Button("Block this site", systemImage: "nosign") { model.features.blockHost(host) }
            }
            if let paused {
                Button("Hide those parts again", systemImage: "eye.slash") {
                    model.features.setPaused(false, host: paused)
                }
            } else {
                LooseningButton(title: "Show hidden parts for now", symbol: "eye", key: "pause-\(host)") { [features = model.features] in
                    features.setPaused(true, host: host)
                }
            }
        } header: {
            Text("This site")
        } footer: {
            if paid { Text("Your own hiding is off on subscriber pages.") }
        }
    }

    private func pick() {
        // On the outer display the panel covers the page, so close it before picking.
        if model.isCompactLayout { model.panel = nil }
        tab.startPicking()
    }
}
