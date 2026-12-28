import FoldCore
import SwiftUI
import UIKit

/// The one address bar. It shows where you are, and tapping it turns the same field into a search box.
/// At the bottom when the phone is closed, in the frame at the top when it is open.
struct AddressBar: View {
    static let height: CGFloat = 48

    let tab: BrowserTab
    @FocusState private var focused: Bool

    private var model: AppModel { AppModel.shared }
    private var editing: Bool { model.isEditingAddress }
    private var small: Bool { tab.barCollapsed && !editing && model.isCompactLayout }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if small {
                    pill
                } else {
                    capsule
                    if editing { cancel }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: AddressBar.height, alignment: .bottom)
        .animation(.snappy(duration: 0.25), value: editing)
        .animation(.snappy(duration: 0.25), value: small)
        .onAppear {
            model.syncAddress()
            if editing { focused = true }
        }
        .onChange(of: tab.id) { model.syncAddress() }
        .onChange(of: tab.url) { model.syncAddress() }
        .onChange(of: focused) {
            if focused { model.beginAddressEditing() }
        }
        .onChange(of: model.isEditingAddress) {
            focused = model.isEditingAddress
        }
        .onChange(of: model.addressFocusRequests) {
            if model.isEditingAddress { focused = true }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // the bar has a fixed height, like the system's
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                if model.isEditingAddress && !model.addressEdited { field.selectAll(nil) }
            }
        }
    }

    // MARK: Parts

    private var capsule: some View {
        HStack(spacing: 0) {
            leading.frame(width: 44, height: AddressBar.height)
            ZStack {
                field
                if !editing { AddressLabel(tab: tab).allowsHitTesting(false) }
            }
            if !editing && tab.url != nil { summarize }
            trailing.frame(width: 44, height: AddressBar.height)
        }
        .frame(height: AddressBar.height)
        .overlay(alignment: .bottom) { LoadingLine(tab: tab) }
        .clipShape(Capsule())
        .modifier(BarSurface(floating: model.isCompactLayout))
        .simultaneousGesture(swipe, including: editing ? .subviews : .all)
    }

    private var field: some View {
        TextField("", text: text)
            .focused($focused)
            .keyboardType(.webSearch)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit { model.commitAddress() }
            .foregroundStyle(Color(uiColor: .label))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                if editing && model.addressText.isEmpty {
                    Text("Search or enter website")
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onKeyPress(.escape) {
                model.endAddressEditing()
                return .handled
            }
            .accessibilityLabel("Address")
            .accessibilityValue(spokenValue)
            .accessibilityIdentifier("address")
    }

    private var spokenValue: String {
        if editing { return model.addressText }
        guard let url = tab.url else { return "" }
        var parts = [SearchEngine.terms(in: url).map { "Search for " + $0 } ?? url.shownHost ?? url.absoluteString]
        if url.scheme?.lowercased() == "http" { parts.append("not secure") }
        if tab.isPrivate { parts.append("private tab") }
        if tab.isLoading { parts.append("loading") }
        return parts.joined(separator: ", ")
    }

    private var text: Binding<String> {
        Binding(
            // Empty while the label is showing, so the two never draw over each other.
            get: { model.isEditingAddress ? model.addressText : "" },
            set: { value in
                guard model.isEditingAddress, value != model.addressText else { return }
                model.addressText = value
                model.addressEdited = true
            }
        )
    }

    @ViewBuilder private var leading: some View {
        if editing || tab.url == nil {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        } else {
            Menu {
                PageMenu(tab: tab)
            } label: {
                Image(systemName: "list.bullet.below.rectangle")
                    .frame(width: 44, height: AddressBar.height)
                    .contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityLabel("Page menu")
            .accessibilityIdentifier("pageMenu")
        }
    }

    /// Opens the notebook with a summary and the box to ask more.
    private var summarize: some View {
        barButton("Summarize this page", "sparkles") { model.summarizePage() }
            .foregroundStyle(Look.shared.theme.accent)
            .accessibilityIdentifier("summarizePage")
    }

    @ViewBuilder private var trailing: some View {
        if editing {
            if !model.addressText.isEmpty {
                barButton("Clear text", "xmark.circle.fill") {
                    model.addressText = ""
                    model.addressEdited = true
                    focused = true
                }
                .foregroundStyle(.secondary)
            }
        } else if tab.url != nil {
            barButton(tab.isLoading ? "Stop" : "Reload", tab.isLoading ? "xmark" : "arrow.clockwise") {
                if tab.isLoading { tab.stop() } else { tab.reload() }
            }
        }
    }

    private func barButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 44, height: AddressBar.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var cancel: some View {
        Button {
            model.endAddressEditing()
        } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.medium))
                .frame(width: AddressBar.height, height: AddressBar.height)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .transition(.scale.combined(with: .opacity))
        .accessibilityLabel("Cancel")
        .accessibilityIdentifier("cancelAddress")
    }

    /// What is left of the bar while reading down a page.
    private var pill: some View {
        Button {
            tab.barCollapsed = false
        } label: {
            Text(tab.url?.shownHost ?? "")
                .font(.footnote)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(height: 30)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel("Show the address bar, \(tab.url?.shownHost ?? "")")
    }

    /// Sideways moves between tabs, up opens them all.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { drag in
                guard !model.isEditingAddress else { return }
                let x = drag.translation.width
                let y = drag.translation.height
                if y < -50 && abs(y) > abs(x) {
                    model.show(.tabs)
                } else if abs(x) > 60 && abs(x) > abs(y) {
                    model.tabs.selectNeighbour(forward: x < 0)
                }
            }
    }
}

/// Glass when it floats over the page, a plain field when it is part of the frame.
private struct BarSurface: ViewModifier {
    let floating: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if floating {
            // Tinted, so the address stays readable over any page, light or dark.
            content.glassEffect(.regular.tint(Chrome.raised.opacity(0.6)).interactive(), in: .capsule)
        } else {
            content.background(Chrome.raised, in: Capsule())
        }
    }
}

/// Host or search terms, centred, over the field while it isn't being edited.
private struct AddressLabel: View {
    let tab: BrowserTab

    private var insecure: Bool { tab.url?.scheme?.lowercased() == "http" }

    var body: some View {
        HStack(spacing: 5) {
            if tab.isPrivate { Image(systemName: "hand.raised.fill").font(.caption) }
            if let url = tab.url {
                if insecure { Text("Not secure").foregroundStyle(.secondary).lineLimit(1).layoutPriority(1) }
                // The glass marks words that were searched for, so they can't pass for a site's name.
                if SearchEngine.terms(in: url) != nil {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                }
                Text(SearchEngine.terms(in: url) ?? url.shownHost ?? url.absoluteString)
                    .lineLimit(1)
                    .truncationMode(SearchEngine.terms(in: url) == nil ? .head : .tail)
            } else {
                Text("Search or enter website").foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: tab.url == nil || AppModel.shared.activeFold != nil ? .leading : .center)
        .accessibilityHidden(true)
    }
}

private struct LoadingLine: View {
    let tab: BrowserTab

    var body: some View {
        GeometryReader { space in
            Rectangle()
                .fill(Look.shared.theme.accent)
                .frame(width: space.size.width * min(max(tab.progress, 0.05), 1))
                .animation(.easeOut(duration: 0.2), value: tab.progress)
        }
        .frame(height: 2)
        .opacity(tab.isLoading ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: tab.isLoading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Everything about the page in front, in the order Safari and Chrome have taught people to expect.
struct PageMenu: View {
    let tab: BrowserTab
    private var model: AppModel { AppModel.shared }

    private var bookmarked: Bool {
        guard let url = tab.url else { return false }
        return model.library.isBookmarked(url)
    }

    var body: some View {
        ControlGroup {
            Button("Share", systemImage: "square.and.arrow.up") {
                if let url = tab.url { Dialogs.share([url], window: tab.webView.window) }
            }
            Button(bookmarked ? "Remove" : "Favorite", systemImage: bookmarked ? "star.fill" : "star") {
                if let url = tab.url { model.library.toggleBookmark(url: url, title: tab.title) }
            }
            Button("Find", systemImage: "magnifyingglass") { tab.showFind() }
        }
        ControlGroup {
            Button("Smaller", systemImage: "textformat.size.smaller") { model.stepZoom(-1) }
            Button("\(Int((Look.shared.zoom(for: tab.url) * 100).rounded()))%") { model.stepZoom(0) }
                .accessibilityLabel("Reset text size")
            Button("Larger", systemImage: "textformat.size.larger") { model.stepZoom(1) }
        }
        .menuActionDismissBehavior(.disabled)
        Section {
            Button("Summarize and ask", systemImage: "sparkles") { model.summarizePage() }
            Button(tab.isReading ? "Close reader" : "Show reader", systemImage: "doc.plaintext") {
                tab.isReading.toggle()
            }
            .disabled(!tab.isReading && tab.article?.isArticle != true)
            .accessibilityIdentifier("reader")
            Button("Blocking on this site", systemImage: "shield.lefthalf.filled") { model.panel = .focus }
        }
        AppMenuItems()
    }
}

/// The parts of the menu that don't need a page.
struct AppMenuItems: View {
    private var model: AppModel { AppModel.shared }

    var body: some View {
        Menu {
            Picker("Appearance", selection: Binding(get: { Look.shared.appearance }, set: { Look.shared.appearance = $0 })) {
                ForEach(Look.Appearance.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        } label: {
            Label("Light or dark", systemImage: Look.shared.appearance.symbol)
        }
        Section {
            Button("New tab", systemImage: "plus") { model.newTab(isPrivate: false) }
            Button("New private tab", systemImage: "hand.raised") { model.newTab(isPrivate: true) }
        }
        Section {
            Button("Favorites and history", systemImage: "book") { model.panel = .library }
            Button("All notes", systemImage: "note.text") { model.show(.allNotes) }
            Button("Personalize", systemImage: "paintpalette") { model.show(.personalize) }
            Button("Settings", systemImage: "gearshape") { model.show(.settings) }
        }
    }
}

extension BrowserTab {
    func showFind() {
        isReading = false
        webView.findInteraction?.presentFindNavigator(showingReplace: false)
        isFinding = true
    }
}
