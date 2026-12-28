import FoldCore
import SwiftUI
import WebKit

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                PersonalizeSections()
                SearchSection()
                NotebookSection()
                delaySection
                globalSection
                sitesSection
                blockedSection
                DataSection()
                AboutSection(blockerFailure: model.tabs.context.blocker.failure)
            }
            .navigationTitle("Settings")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    private var delaySection: some View {
        let features = model.features
        let loosening = model.loosening
        let binding = Binding(
            get: { features.delaysLoosening && loosening.remaining["delay"] == nil },
            set: { value in
                if value {
                    loosening.cancel("delay")
                    features.delaysLoosening = true
                } else {
                    loosening.request("delay", delayed: features.delaysLoosening) {
                        features.delaysLoosening = false
                    }
                }
            }
        )
        return Section {
            Toggle("Delay before allowing again", isOn: binding)
        } footer: {
            if let left = loosening.remaining["delay"] {
                Text("The delay turns off in \(left) s.").monospacedDigit()
            } else {
                Text("Allowing something waits \(Int(FeatureStore.loosenDelay)) seconds. Blocking is immediate.")
            }
        }
    }

    private var globalSection: some View {
        Section {
            ForEach(model.features.catalog.global) { feature in
                FeatureToggle(id: feature.id, name: feature.name, detail: feature.detail)
            }
        } header: {
            Text("Every site")
        } footer: {
            Text("Switch something off to block it.")
        }
    }

    private var sitesSection: some View {
        Section("Sites") {
            ForEach(model.features.catalog.sites) { site in
                DisclosureGroup {
                    ForEach(site.features) { feature in
                        FeatureToggle(id: feature.id, name: feature.name, detail: feature.detail)
                    }
                } label: {
                    Label(site.name, systemImage: site.symbol)
                }
            }
        }
    }

    @ViewBuilder private var blockedSection: some View {
        if !model.features.blockedHosts.isEmpty {
            Section("Blocked sites") {
                ForEach(model.features.blockedHosts, id: \.self) { host in
                    HStack {
                        Text(host)
                        Spacer()
                        LooseningButton(title: "Unblock", key: "host-\(host)") { [features = model.features] in
                            features.unblockHost(host)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

}

private struct SearchSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Picker("Search engine", selection: $model.searchEngine) {
                ForEach(SearchEngine.allCases) { engine in
                    Text(engine.name).tag(engine)
                }
            }
            Toggle("Search suggestions", isOn: $model.showsSearchSuggestions)
        } header: {
            Text("Search")
        } footer: {
            Text("Suggestions send what you type to \(model.searchEngine.name). Never in private tabs.")
        }
    }
}

private struct NotebookSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle("Keep summaries and answers", isOn: $model.keepsAnswers)
        } header: {
            Text("Notebook")
        } footer: {
            Text("They are saved with your notes on this iPhone. Never from private tabs.")
        }
    }
}

private struct DataSection: View {
    @State private var confirming = false
    @State private var cleared = false

    var body: some View {
        Section {
            Button("Clear website data", role: .destructive) { confirming = true }
                .confirmationDialog("Clear cookies and website data?", isPresented: $confirming,
                                    titleVisibility: .visible) {
                    Button("Clear website data", role: .destructive) { clear() }
                    Button("Cancel", role: .cancel) {}
                }
            if cleared {
                Text("Website data cleared.").font(.footnote).foregroundStyle(.secondary)
            }
        } footer: {
            Text("This signs you out of websites.")
        }
    }

    private func clear() {
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {
            SiteIcons.shared.clear()
            cleared = true
        }
    }
}

private struct AboutSection: View {
    let blockerFailure: String?

    var body: some View {
        if let blockerFailure {
            Section("Ad blocking") {
                Text(blockerFailure)
            }
        }
        Section("Acknowledgements") {
            Text("Parts adapted from Firefox for iOS by Mozilla, under the Mozilla Public License 2.0.")
            Text("Ad blocking rules from EasyList, under CC BY-SA 3.0.")
            Text("Readability by Mozilla, under the Apache License 2.0.")
            Text("DOMPurify by Cure53, under the Apache License 2.0 or MPL 2.0.")
        }
        Section("Privacy") {
            Text("Foldmark has no accounts and no analytics, and only loads the pages you open.")
        }
    }
}
