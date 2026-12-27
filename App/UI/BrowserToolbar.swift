import FoldCore
import SwiftUI

/// The system bars. State comes in as values so the bars redraw when the page changes.
struct BrowserToolbar: ToolbarContent {
    let tab: BrowserTab
    let canGoBack: Bool
    let canGoForward: Bool
    let tabCount: Int

    private var model: AppModel { AppModel.shared }

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            AddressButton(tab: tab)
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Back", systemImage: "chevron.backward") { tab.goBack() }
                .disabled(!canGoBack)
                .accessibilityIdentifier("back")
            Button("Forward", systemImage: "chevron.forward") { tab.goForward() }
                .disabled(!canGoForward)
                .accessibilityIdentifier("forward")
        }
        .visibilityPriority(.high)
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Notes", systemImage: "note.text") { model.togglePanel(.notes) }
                .accessibilityIdentifier("notes")
            Button("Assistant", systemImage: "text.bubble") { model.togglePanel(.assistant) }
                .accessibilityIdentifier("assistant")
            Button("Tabs", systemImage: "square.on.square") { model.show(.tabs) }
                .accessibilityValue("\(tabCount)")
                .accessibilityIdentifier("tabs")
        }
        ToolbarOverflowMenu {
            OverflowItems(tab: tab)
        }
    }
}

private struct OverflowItems: View {
    let tab: BrowserTab
    private var model: AppModel { AppModel.shared }

    private var bookmarked: Bool {
        guard let url = tab.url else { return false }
        return model.library.isBookmarked(url)
    }

    var body: some View {
        Group {
            Button(tab.isReading ? "Close reader" : "Reader", systemImage: "doc.plaintext") {
                tab.isReading.toggle()
            }
            .disabled(!tab.isReading && tab.article?.isArticle != true)
            .accessibilityIdentifier("reader")
            Button("Focus", systemImage: "eye.slash") { model.panel = .focus }
            Button(bookmarked ? "Remove bookmark" : "Add bookmark",
                   systemImage: bookmarked ? "bookmark.fill" : "bookmark") {
                if let url = tab.url { model.library.toggleBookmark(url: url, title: tab.title) }
            }
            .disabled(tab.url == nil)
            Button("Share", systemImage: "square.and.arrow.up") {
                if let url = tab.url { Dialogs.share([url], window: tab.webView.window) }
            }
            .disabled(tab.url == nil)
            Button("Find in page", systemImage: "magnifyingglass") { tab.showFind() }
                .disabled(tab.url == nil)
        }
        Group {
            Button(tab.isLoading ? "Stop" : "Reload",
                   systemImage: tab.isLoading ? "xmark" : "arrow.clockwise") {
                if tab.isLoading { tab.stop() } else { tab.reload() }
            }
            .disabled(tab.url == nil)
            Button("New private tab", systemImage: "hand.raised") {
                model.tabs.newTab(url: nil, isPrivate: true, select: true)
            }
            Button("Library", systemImage: "books.vertical") { model.show(.library) }
            Button("Settings", systemImage: "gearshape") { model.show(.settings) }
        }
    }
}

extension BrowserTab {
    func showFind() {
        isReading = false
        webView.findInteraction?.presentFindNavigator(showingReplace: false)
    }
}

/// Host and connection state. Opens the address screen.
private struct AddressButton: View {
    let tab: BrowserTab

    private var insecure: Bool { tab.url?.scheme?.lowercased() == "http" }

    private var label: String {
        guard let url = tab.url else { return "Search or enter address" }
        return SiteHost.of(url) ?? url.absoluteString
    }

    var body: some View {
        Button {
            AppModel.shared.show(.address)
        } label: {
            HStack(spacing: 4) {
                if tab.isPrivate { Image(systemName: "hand.raised.fill") }
                if insecure {
                    Text("Not secure").foregroundStyle(.secondary)
                } else if tab.url?.scheme?.lowercased() == "https" {
                    Image(systemName: "lock.fill").font(.caption)
                }
                Text(label).lineLimit(1).truncationMode(.middle)
            }
            .font(.subheadline)
            .frame(minWidth: 120, maxWidth: 320, minHeight: 36)
        }
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("address")
    }

    private var accessibilityText: String {
        var parts = ["Address", label]
        if tab.isPrivate { parts.append("private tab") }
        if insecure { parts.append("not secure") }
        if tab.url?.scheme?.lowercased() == "https" { parts.append("secure connection") }
        return parts.joined(separator: ", ")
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
            Button("Address") { model.show(.address) }.keyboardShortcut("l", modifiers: .command)
            Button("New tab") { newTab(isPrivate: false) }.keyboardShortcut("t", modifiers: .command)
            Button("New private tab") { newTab(isPrivate: true) }.keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Close tab") { model.tabs.close(model.tabs.selectedID) }.keyboardShortcut("w", modifiers: .command)
            Button("Reopen tab") { model.tabs.reopenLast() }.keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Library") { model.show(.library) }.keyboardShortcut("y", modifiers: .command)
            Button("Settings") { model.show(.settings) }.keyboardShortcut(",", modifiers: .command)
        }
    }

    private func newTab(isPrivate: Bool) {
        model.tabs.newTab(url: nil, isPrivate: isPrivate, select: true)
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
