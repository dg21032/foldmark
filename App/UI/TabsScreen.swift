import SwiftUI

/// All tabs as previews, with private ones on their own side.
struct TabsScreen: View {
    private enum Part: String, CaseIterable, Identifiable {
        case tabs = "Tabs", secluded = "Private", favorites = "Favorites", history = "History"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @State private var part: Part = AppModel.shared.tabs.selected.isPrivate ? .secluded : .tabs
    @State private var personalizing = false

    private let columns = [GridItem(.adaptive(minimum: 140, maximum: 240), spacing: 16)]
    private var showsPrivate: Bool { part == .secluded }
    private var shown: [BrowserTab] { model.tabs.tabs.filter { $0.isPrivate == showsPrivate } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Show", selection: $part) {
                    ForEach(Part.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 460)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("tabsPart")
                switch part {
                case .tabs, .secluded: grid
                case .favorites: LibraryList(part: .favorites).id(part)
                case .history: LibraryList(part: .history).id(part)
                }
            }
            .toolbarTitleDisplayMode(.inline)
            .toolbar { items }
        }
        .sheet(isPresented: $personalizing) { PersonalizeScreen() }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(shown) { tab in
                    TabCard(tab: tab, selected: tab.id == model.tabs.selectedID) {
                        model.tabs.select(tab.id)
                        model.screen = nil
                    }
                }
            }
            .padding(16)
            .animation(.snappy, value: shown.map(\.id))
        }
        .overlay {
            if shown.isEmpty && showsPrivate {
                ContentUnavailableView("No private tabs", systemImage: "hand.raised",
                                       description: Text("Pages in private tabs aren't remembered."))
            }
        }
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done", systemImage: "checkmark") { model.screen = nil }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button("New tab", systemImage: "plus") { model.newTab(isPrivate: showsPrivate) }
                .tint(.primary)
                .accessibilityIdentifier("newTab")
            Button("Personalize", systemImage: "paintpalette") { personalizing = true }
                .tint(.primary)
                .accessibilityIdentifier("tabsPersonalize")
        }
    }
}

private struct TabCard: View {
    let tab: BrowserTab
    let selected: Bool
    let open: () -> Void

    private var title: String {
        if tab.url == nil { return "Start page" }
        if !tab.title.isEmpty { return tab.title }
        return tab.url?.shownHost ?? "New tab"
    }

    var body: some View {
        VStack(spacing: 8) {
            Button(action: open) { preview }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .overlay(alignment: .topTrailing) { close }
            HStack(spacing: 6) {
                if tab.url != nil { SiteIcon(url: tab.url, size: 16) }
                Text(title).font(.caption.weight(.medium)).lineLimit(1)
            }
            .accessibilityHidden(true)
        }
    }

    private var preview: some View {
        Color(uiColor: .secondarySystemBackground)
            .aspectRatio(0.82, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if let image = tab.snapshot, tab.url != nil {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if tab.url != nil {
                    SiteIcon(url: tab.url, size: 48).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Image(systemName: "star")
                        .font(.title)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Look.shared.theme.accent : Color.primary.opacity(0.12), lineWidth: selected ? 3 : 1)
            }
            .contentShape(Rectangle())
    }

    private var close: some View {
        Button {
            AppModel.shared.tabs.close(tab.id)
        } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.bold))
                .frame(width: 26, height: 26)
                .background(.regularMaterial, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close \(title)")
    }
}
