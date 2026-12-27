import FoldCore
import SwiftUI

struct FocusPanel: View {
    @Environment(AppModel.self) private var model
    let tab: BrowserTab
    @State private var pending: Loosening?

    init(tab: BrowserTab) {
        self.tab = tab
    }

    private var host: String? { SiteHost.of(tab.url) }

    var body: some View {
        List {
            if let host {
                siteSection(host)
                customSection(host)
                actionSection(host)
            }
            globalSection
        }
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

    @ViewBuilder private func customSection(_ host: String) -> some View {
        let rules = model.features.customRules.filter { SiteHost.matches(host, $0.host) }
        if !rules.isEmpty {
            Section("Hidden by you") {
                ForEach(rules) { rule in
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
        let blocked = model.features.blockedHosts.first { SiteHost.matches(host, $0) }
        let paused = model.features.pausedHosts.first { SiteHost.matches(host, $0) }
        return Section(host) {
            Button("Hide something on this page", systemImage: "hand.tap") { pick() }
                .disabled(tab.verdict != .allow || tab.error != nil)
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
