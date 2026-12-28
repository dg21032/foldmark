import SwiftUI

/// The open tabs, always in view across the top of the open phone.
struct TabStrip: View {
    static let height: CGFloat = 40

    @Environment(AppModel.self) private var model

    private var shown: [BrowserTab] {
        let isPrivate = model.tabs.selected.isPrivate
        return model.tabs.tabs.filter { $0.isPrivate == isPrivate }
    }

    var body: some View {
        HStack(spacing: 4) {
            GeometryReader { space in
                let width = min(max(space.size.width / CGFloat(max(shown.count, 1)), 112), 220)
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(shown) { tab in
                                StripTab(tab: tab, selected: tab.id == model.tabs.selectedID)
                                    .frame(width: width)
                                    .id(tab.id)
                            }
                        }
                        .animation(.snappy(duration: 0.2), value: shown.map(\.id))
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .onChange(of: model.tabs.selectedID, initial: true) {
                        withAnimation(.snappy) { reader.scrollTo(model.tabs.selectedID) }
                    }
                }
            }
            Button("New tab", systemImage: "plus") { model.newTab(isPrivate: model.tabs.selected.isPrivate) }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .frame(width: 44, height: TabStrip.height)
                .contentShape(Rectangle())
                .accessibilityIdentifier("stripNewTab")
        }
        .frame(height: TabStrip.height)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabStrip")
    }
}

private struct StripTab: View {
    let tab: BrowserTab
    let selected: Bool

    private var model: AppModel { AppModel.shared }

    private var title: String {
        if tab.url == nil { return "New tab" }
        return tab.title.isEmpty ? (tab.url?.shownHost ?? "New tab") : tab.title
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if selected { return }
                model.endAddressEditing()
                model.tabs.select(tab.id)
            } label: {
                HStack(spacing: 8) {
                    if tab.isPrivate {
                        Image(systemName: "hand.raised.fill").font(.caption)
                    } else if tab.url != nil {
                        SiteIcon(url: tab.url, size: 18)
                    } else {
                        Image(systemName: "star").font(.caption)
                    }
                    Text(title)
                        .font(.footnote.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 12)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            if selected {
                Button("Close \(title)", systemImage: "xmark") { model.tabs.close(tab.id) }
                    .labelStyle(.iconOnly)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Chrome.raised)
            }
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Close tab", systemImage: "xmark") { model.tabs.close(tab.id) }
            if let url = tab.url {
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    model.tabs.newTab(url: url, isPrivate: tab.isPrivate, select: true)
                }
            }
            Button("All tabs", systemImage: "square.grid.2x2") { model.show(.tabs) }
        }
    }
}

/// The open phone's frame: tabs, then back, forward and the address.
struct TopChrome: View {
    let tab: BrowserTab
    /// Space above for the clock when the open phone stands tall. The tabs share that row.
    let statusHeight: CGFloat

    private var sharesRow: Bool { Look.shared.showsTabStrip && statusHeight > 60 }

    var body: some View {
        VStack(spacing: 4) {
            if Look.shared.showsTabStrip { TabStrip().padding(.trailing, sharesRow ? 122 : 0) }
            HStack(spacing: 4) {
                arrow("Back", "chevron.backward", enabled: tab.canGoBack, id: "back") { tab.goBack() }
                arrow("Forward", "chevron.forward", enabled: tab.canGoForward, id: "forward") { tab.goForward() }
                AddressBar(tab: tab).padding(.leading, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, sharesRow ? 24 - statusHeight : 4)
        .padding(.bottom, 8)
    }

    private func arrow(_ title: String, _ symbol: String, enabled: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(enabled ? Color.primary : Color.primary.opacity(0.25))
                .frame(width: 44, height: AddressBar.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Colours of the frame around the page.
@MainActor enum Chrome {
    static let raised = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.24, alpha: 1) : .white })
    static let secluded = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark ? UIColor(red: 0.13, green: 0.10, blue: 0.20, alpha: 1) : UIColor(red: 0.86, green: 0.84, blue: 0.94, alpha: 1)
    })

    static func frame(isPrivate: Bool) -> Color { isPrivate ? secluded : Look.shared.theme.frame }
}
