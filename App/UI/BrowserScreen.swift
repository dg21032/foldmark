import FoldCore
import SwiftUI

/// Root view: the page, its panel beside it (inner display) or in a sheet (outer display), and the bars.
struct BrowserScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The sheet on screen now. A dismissal reports only "nil", so this says which one went away.
    @State private var shownSheet: ActiveSheet?

    private var isCompact: Bool { sizeClass != .regular }

    var body: some View {
        NavigationStack {
            content
                .toolbarTitleDisplayMode(.inline)
                .toolbar { bars }
        }
        .background { KeyboardShortcuts() }
        .sheet(item: sheetBinding) { sheet in
            SheetContent(sheet: sheet)
                .onAppear { shownSheet = sheet }
        }
        .onChange(of: isCompact, initial: true) {
            model.isCompactLayout = isCompact
        }
        .onChange(of: model.features.revision) {
            for tab in model.tabs.tabs { tab.applyFeatureRules() }
        }
        .onChange(of: model.notes.notes) {
            for tab in model.tabs.tabs { tab.refreshHighlights() }
        }
    }

    private var bars: BrowserToolbar {
        let tab = model.tabs.selected
        return BrowserToolbar(tab: tab, canGoBack: tab.canGoBack, canGoForward: tab.canGoForward,
                              tabCount: model.tabs.tabs.count)
    }

    @ViewBuilder private var content: some View {
        if !isCompact, let panel = model.panel {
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
        }
    }

    @ViewBuilder private func screenView(_ screen: AppScreen) -> some View {
        switch screen {
        case .address: AddressScreen()
        case .tabs: TabsScreen()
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
            HStack {
                Text(panel.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark") { model.panel = nil }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            panelBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var panelBody: some View {
        let tab = model.tabs.selected
        switch panel {
        case .notes: NotesPanel(tab: tab).id(tab.id)
        case .assistant: AssistantView(tab: tab).id(tab.id)
        case .focus: FocusPanel(tab: tab).id(tab.id)
        }
    }
}
