import FoldCore
import SwiftUI
import UIKit

/// Root view: the page, its panel beside it (inner display) or in a sheet (outer display), and the bars.
struct BrowserScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The sheet on screen now. A dismissal reports only "nil", so this says which one went away.
    @State private var shownSheet: ActiveSheet?

    @State private var keyboardShown = false
    @State private var window = CGSize.zero
    @State private var statusHeight: CGFloat = 0

    private var isCompact: Bool { sizeClass != .regular }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !isCompact { TopChrome(tab: model.tabs.selected, statusHeight: statusHeight).zIndex(1) }
                content
                    .accessibilityHidden(model.isEditingAddress)
                    .overlay {
                        if model.isEditingAddress {
                            AddressSuggestions(tab: model.tabs.selected).transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.18), value: model.isEditingAddress)
                    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { statusHeight = $0 }
            // One frame around the page. The Duo's column of buttons and status sits on it too.
            .background(Chrome.frame(isPrivate: model.tabs.selected.isPrivate).ignoresSafeArea())
            .toolbarTitleDisplayMode(.inline)
            .toolbarVisibility(isCompact ? .automatic : .hidden, for: .navigationBar)
            .toolbar { bars }
        }
        .background {
            // Measured inside `ignoresSafeArea`, so this is the whole window, keyboard or not.
            Color.clear
                .onGeometryChange(for: CGSize.self) { $0.size } action: { window = $0 }
                .onGeometryChange(for: ClosedRange<CGFloat>?.self) { space in
                    space.reservedRegions(kind: .division)
                        .first { $0.isActive && $0.frame.height > $0.frame.width }
                        .map { $0.frame.minX...$0.frame.maxX }
                } action: { model.activeFold = $0 }
                .ignoresSafeArea()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            // Only for the page's own fields. The address bar must never vanish from under its keyboard.
            keyboardShown = model.tabs.selected.isTypingOnPage
            model.tabs.selected.updateFinding()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
            let tab = model.tabs.selected
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                tab.updateFinding()
            }
        }
        .fullScreenCover(item: coverBinding) { screen in
            if screen == .tabs { TabsScreen() } else { NotesLibrary() }
        }
        .background { KeyboardShortcuts() }
        .sheet(item: sheetBinding) { sheet in
            SheetContent(sheet: sheet)
                .onAppear { shownSheet = sheet }
        }
        .onChange(of: isCompact, initial: true) {
            model.layoutChanged(isCompact: isCompact)
        }
        .onChange(of: model.features.revision) {
            for tab in model.tabs.tabs { tab.applyFeatureRules() }
        }
        .onChange(of: model.notes.notes) {
            for tab in model.tabs.tabs { tab.refreshHighlights() }
        }
    }

    /// On the outer display the address bar sits at the bottom. It makes way for the keyboard
    /// when that is for something on the page.
    @ViewBuilder private var bottomBar: some View {
        if isCompact && (model.isEditingAddress || (!keyboardShown && !model.tabs.selected.isFinding)) {
            AddressBar(tab: model.tabs.selected)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
    }

    /// The tabs and the full notebook take the whole screen. The notebook presents the note editor itself.
    private var coverBinding: Binding<AppScreen?> {
        Binding(
            get: {
                switch model.screen {
                case .tabs: return model.isEditingNote ? nil : .tabs
                case .allNotes: return .allNotes
                default: return nil
                }
            },
            set: { if $0 == nil && (model.screen == .allNotes || model.screen == .tabs) { model.screen = nil } }
        )
    }

    private var bars: BrowserToolbar {
        let tab = model.tabs.selected
        return BrowserToolbar(tab: tab, canGoBack: tab.canGoBack, canGoForward: tab.canGoForward,
                              tabCount: model.tabs.tabs.count, isCompact: isCompact)
    }

    @ViewBuilder private var content: some View {
        // Closed, the panel is a sheet, so this only ever shows the page.
        SplitPane(window: window, showsSide: sidePanel != nil) {
            PageView(tab: model.tabs.selected)
        } side: {
            if let sidePanel { PanelView(panel: sidePanel)
                    // The system's buttons reach a little above their own space when they lie along the bottom.
                    .padding(.bottom, window.height > window.width ? 12 : 0)
                    .modifier(Paper()) }
        }
    }

    /// The panel beside the page. The notebook needs a page to be about.
    private var sidePanel: Panel? {
        guard !isCompact, let panel = model.panel, panel != .notebook || model.tabs.selected.url != nil else { return nil }
        return panel
    }

    private var sheetBinding: Binding<ActiveSheet?> {
        Binding(
            get: {
                // The editor is presented from the root, so folding the phone does not dismiss it.
                if model.screen == .allNotes { return nil }
                if model.isEditingNote { return .editor }
                if model.screen == .tabs { return nil }
                if let screen = model.screen { return .screen(screen) }
                if isCompact, let panel = model.panel { return .panel(panel) }
                return nil
            },
            set: { value in
                guard value == nil, let shown = shownSheet else { return }
                switch shown {
                case .editor:
                    break // closes only through its own buttons
                case .screen(let screen):
                    if model.screen == screen { model.screen = nil }
                case .panel:
                    // Unfolding also dismisses the sheet; only a real dismissal closes the panel.
                    if model.isCompactLayout, !model.isEditingNote, model.screen == nil { model.panel = nil }
                }
            }
        )
    }
}

enum ActiveSheet: Identifiable {
    case screen(AppScreen)
    case panel(Panel)
    case editor

    var id: String {
        switch self {
        case .screen(let screen): return "screen-" + screen.rawValue
        // One identity for all panels, so switching panels does not re-present the sheet.
        case .panel: return "panel"
        case .editor: return "editor"
        }
    }
}

private struct SheetContent: View {
    @Environment(AppModel.self) private var model
    let sheet: ActiveSheet

    var body: some View {
        switch sheet {
        case .editor:
            NoteEditor()
        case .screen(let screen):
            screenView(screen)
        case .panel(let panel):
            PanelView(panel: model.panel ?? panel)
                .toolbarVerticalBehavior(.disabled) // no bars here, so use the full width
                .presentationDetents([.fraction(0.62), .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.62)))
                .presentationBackground(Color(uiColor: .systemBackground))
        }
    }

    @ViewBuilder private func screenView(_ screen: AppScreen) -> some View {
        switch screen {
        case .tabs, .allNotes: EmptyView() // presented full screen
        case .settings: SettingsScreen()
        case .personalize: PersonalizeScreen()
        }
    }
}

struct PanelView: View {
    @Environment(AppModel.self) private var model
    let panel: Panel

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(panel.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if panel != .library, let host = model.tabs.selected.url?.shownHost {
                        Text(host).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if panel == .notebook {
                    Button("All notes", systemImage: "books.vertical") {
                        model.notebookPage = model.tabs.selected.url.flatMap { PageKey($0) }.flatMap { model.notes.notes(for: $0).isEmpty ? nil : $0 }
                        model.show(.allNotes)
                    }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
                        .accessibilityIdentifier("allNotes")
                }
                Button("Close", systemImage: "xmark") { model.closePanel() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.top, 12)
            panelBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var panelBody: some View {
        let tab = model.tabs.selected
        switch panel {
        case .notebook: NotebookView(tab: tab).id(tab.id)
        case .focus: FocusPanel(tab: tab).id(tab.id)
        case .library: LibraryPanel()
        }
    }
}
