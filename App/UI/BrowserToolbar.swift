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
        if !isCompact {
            ToolbarItem(placement: .principal) {
                AddressBar(tab: tab).frame(minWidth: 280, idealWidth: 520, maxWidth: 560)
            }
        }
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
            Button("Notes", systemImage: "note.text") { model.togglePanel(.notes) }
                .tint(.primary)
                .accessibilityIdentifier("notes")
            Button("Assistant", systemImage: "text.bubble") { model.togglePanel(.assistant) }
                .tint(.primary)
                .accessibilityIdentifier("assistant")
            tabsButton
        }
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
            Button("Find") { model.tabs.selected.showFind() }.keyboardShortcut("f", modifiers: .command)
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
            Button("Library") { model.show(.library) }.keyboardShortcut("y", modifiers: .command)
            Button("Settings") { model.show(.settings) }.keyboardShortcut(",", modifiers: .command)
        }
    }

    private func newTab(isPrivate: Bool) {
        model.newTab(isPrivate: isPrivate)
    }

    private func toggleReader() {
        let tab = model.tabs.selected
        if tab.isReading || tab.article?.isArticle == true { tab.isReading.toggle() }
    }

    private func toggleBookmark() {
        let tab = model.tabs.selected
        if let url = tab.url { model.library.toggleBookmark(url: url, title: tab.title) }
    }
}
