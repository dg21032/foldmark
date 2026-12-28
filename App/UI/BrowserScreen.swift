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
    @Environment(\.colorScheme) private var scheme

    private var isCompact: Bool { sizeClass != .regular }

    var body: some View {
        NavigationStack {
            content
                .accessibilityHidden(model.isEditingAddress)
                .overlay {
                    if model.isEditingAddress {
                        AddressSuggestions(tab: model.tabs.selected).transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.18), value: model.isEditingAddress)
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
                .background(pageColor.ignoresSafeArea())
                .toolbarTitleDisplayMode(.inline)
                .toolbar { bars }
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
        .fullScreenCover(isPresented: tabsBinding) { TabsScreen() }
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

    /// The page's own background behind the bars, as long as the clock stays readable on it.
    private var pageColor: Color {
        let tab = model.tabs.selected
        guard !model.isEditingAddress, tab.url != nil, !tab.isCovered, !tab.isReading,
              let color = tab.pageColor, color.isDark == (scheme == .dark) else {
            return Color(uiColor: .systemBackground)
        }
        return Color(uiColor: color)
    }

    private var tabsBinding: Binding<Bool> {
        Binding(get: { model.screen == .tabs && !model.isEditingNote },
                set: { if !$0 && model.screen == .tabs { model.screen = nil } })
    }

    private var bars: BrowserToolbar {
        let tab = model.tabs.selected
        return BrowserToolbar(tab: tab, canGoBack: tab.canGoBack, canGoForward: tab.canGoForward,
                              tabCount: model.tabs.tabs.count, isCompact: isCompact)
    }

    @ViewBuilder private var content: some View {
        if !isCompact, let panel = model.panel, model.tabs.selected.url != nil {
            ArrangementView {
                PageView(tab: model.tabs.selected)
                    .splitArrangementLayoutRatio(0.62)
            } secondary: {
                PanelView(panel: panel)
            }
            .arrangementViewStyle(.split)
        } else {
            PageView(tab: model.tabs.selected)
        }
    }

    private var sheetBinding: Binding<ActiveSheet?> {
        Binding(
            get: {
                // The editor is presented from the root, so folding the phone does not dismiss it.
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
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationBackground(Color(uiColor: .systemBackground))
        }
    }

    @ViewBuilder private func screenView(_ screen: AppScreen) -> some View {
        switch screen {
        case .tabs: EmptyView() // presented full screen
        case .library: LibraryScreen()
        case .settings: SettingsScreen()
        case .allNotes: NotesLibrary()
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
                    if let host = model.tabs.selected.url?.shownHost {
                        Text(host).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if panel == .notebook {
                    Button("All notes", systemImage: "books.vertical") { model.show(.allNotes) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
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
        }
    }
}

extension UIColor {
    var isDark: Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return false }
        return 0.299 * red + 0.587 * green + 0.114 * blue < 0.5
    }
}
