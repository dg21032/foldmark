import FoldCore
import SwiftUI

struct FocusPanel: View {
    @Environment(AppModel.self) private var model
    let tab: BrowserTab
    @State private var pending: Loosening?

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
        .sheet(item: $pending) { change in
            CountdownSheet(change: change)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focusPanel")
    }

    @ViewBuilder private func siteSection(_ host: String) -> some View {
        if let site = model.features.catalog.site(for: host) {
            Section(site.name) {
                ForEach(site.features) { feature in
                    BanToggle(featureID: feature.id, name: feature.name, detail: feature.detail, pending: $pending)
                }
            }
        }
    }

    private var globalSection: some View {
        Section("Every site") {
            ForEach(model.features.catalog.global) { feature in
                BanToggle(featureID: feature.id, name: feature.name, detail: feature.detail, pending: $pending)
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
                        Button("Remove") { remove(rule) }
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
                Button("Unblock this site", systemImage: "lock.open") { unblock(blocked) }
            } else {
                Button("Block this site", systemImage: "nosign") { model.features.blockHost(host) }
            }
            if let paused {
                Button("Hide those parts again", systemImage: "eye.slash") {
                    model.features.setPaused(false, host: paused)
                }
            } else {
                Button("Show hidden parts for now", systemImage: "eye") { pause(host) }
            }
        } header: {
            Text("This site")
        } footer: {
            if paid { Text("Your own hiding is off on subscriber pages.") }
        }
    }

    private func remove(_ rule: CustomRule) {
        let features = model.features
        Loosening.request("Show this part again", pending: $pending) {
            features.removeRule(rule.id)
        }
    }

    private func unblock(_ host: String) {
        let features = model.features
        Loosening.request("Unblock \(host)", pending: $pending) {
            features.unblockHost(host)
        }
    }

    private func pause(_ host: String) {
        let features = model.features
        Loosening.request("Show hidden parts of \(host)", pending: $pending) {
            features.setPaused(true, host: host)
        }
    }

    private func pick() {
        // On the outer display the panel covers the page, so close it before picking.
        if model.isCompactLayout { model.panel = nil }
        tab.startPicking()
    }
}
