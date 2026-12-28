import FoldCore
import SwiftUI

/// The system bars. On the outer display they become the column of buttons at the side.
struct BrowserToolbar: ToolbarContent {
    let tab: BrowserTab
    let canGoBack: Bool
    let canGoForward: Bool
    let tabCount: Int
    let isCompact: Bool

    private var model: AppModel { AppModel.shared }

    var body: some ToolbarContent {
        // The same order in every pose: moving through pages, then the panels, then tabs.
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Back", systemImage: "chevron.backward") { tab.goBack() }
                .disabled(!canGoBack)
                .tint(.primary)
                .accessibilityIdentifier("back")
            if canGoForward {
                Button("Forward", systemImage: "chevron.forward") { tab.goForward() }
                    .tint(.primary)
                    .accessibilityIdentifier("forward")
            }
        }
        .visibilityPriority(.high)
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItemGroup(placement: .bottomBar) {
            notebookButton
            tabsButton
        }
        .visibilityPriority(.high)
        if !isCompact {
            ToolbarItemGroup(placement: .bottomBar) {
                panelButton("Blocking", "shield.lefthalf.filled", .focus)
                panelButton("Library", "book", .library)
            }
        }
        if isCompact {
            ToolbarOverflowMenu { AppMenuItems() }
        } else {
            // The system keeps its overflow in the top bar, which the tabs replace when the phone is open.
            ToolbarItem(placement: .bottomBar) {
                Menu("Settings and more", systemImage: "gearshape") { AppMenuItems() }
                    .tint(.primary)
                    .accessibilityIdentifier("appMenu")
            }
        }
    }

    private var notebookButton: some View {
        Button("Notebook", systemImage: "note.text") {
            // Without a page there is nothing to write on, so show everything written so far.
            if tab.url == nil { model.show(.allNotes) } else { model.togglePanel(.notebook) }
        }
        .tint(model.panel == .notebook && tab.url != nil ? Look.shared.theme.accent : .primary)
        .accessibilityValue(noteCount == 1 ? "1 note on this page" : "\(noteCount) notes on this page")
        .accessibilityIdentifier("notes")
    }

    private func panelButton(_ title: String, _ symbol: String, _ panel: Panel) -> some View {
        Button(title, systemImage: symbol) { model.togglePanel(panel) }
            .tint(model.panel == panel ? Look.shared.theme.accent : .primary)
            .accessibilityAddTraits(model.panel == panel ? [.isSelected] : [])
            .accessibilityIdentifier("panel-\(panel.rawValue)")
    }

    private var noteCount: Int {
        tab.url.flatMap { PageKey($0) }.map { model.notes.notes(for: $0).count } ?? 0
    }

    private var tabsButton: some View {
        Button("Tabs", systemImage: "square.on.square") { model.show(.tabs) }
            .tint(.primary)
            .contextMenu { AppMenuItems() }
            .accessibilityValue("\(tabCount)")
            .accessibilityIdentifier("tabs")
    }
}

/// Hardware keyboard shortcuts, kept on hidden buttons so they work while menus are closed.
struct KeyboardShortcuts: View {
    private var model: AppModel { AppModel.shared }

    var body: some View {
        ZStack {
            pageButtons
            appButtons
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private var pageButtons: some View {
        Group {
            Button("Back") { model.tabs.selected.goBack() }.keyboardShortcut("[", modifiers: .command)
            Button("Forward") { model.tabs.selected.goForward() }.keyboardShortcut("]", modifiers: .command)
            Button("Reload") { model.tabs.selected.reload() }.keyboardShortcut("r", modifiers: .command)
            Button("Notebook") { model.togglePanel(.notebook) }.keyboardShortcut("e", modifiers: .command)
            Button("Find") { model.tabs.selected.showFind() }.keyboardShortcut("f", modifiers: .command)
            Button("Zoom in") { zoom(1) }.keyboardShortcut("+", modifiers: .command)
            Button("Zoom out") { zoom(-1) }.keyboardShortcut("-", modifiers: .command)
            Button("Reader") { toggleReader() }.keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Bookmark") { toggleBookmark() }.keyboardShortcut("d", modifiers: .command)
        }
    }

    private var appButtons: some View {
        Group {
            Button("Address") { model.beginAddressEditing() }.keyboardShortcut("l", modifiers: .command)
            Button("New tab") { newTab(isPrivate: false) }.keyboardShortcut("t", modifiers: .command)
            Button("New private tab") { newTab(isPrivate: true) }.keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Close tab") { model.tabs.close(model.tabs.selectedID) }.keyboardShortcut("w", modifiers: .command)
            Button("Reopen tab") { model.tabs.reopenLast() }.keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Library") { model.togglePanel(.library) }.keyboardShortcut("y", modifiers: .command)
            Button("Settings") { model.show(.settings) }.keyboardShortcut(",", modifiers: .command)
        }
    }

    private func newTab(isPrivate: Bool) {
        model.newTab(isPrivate: isPrivate)
    }

    private func zoom(_ direction: Int) { model.stepZoom(direction) }

    private func toggleReader() {
        let tab = model.tabs.selected
        if tab.isReading || tab.article?.isArticle == true { tab.isReading.toggle() }
    }

    private func toggleBookmark() {
        let tab = model.tabs.selected
        if let url = tab.url { model.library.toggleBookmark(url: url, title: tab.title) }
    }
}
