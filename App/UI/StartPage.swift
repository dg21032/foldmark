import FoldCore
import SwiftUI

struct StartPage: View {
    @Environment(AppModel.self) private var model
    let tab: BrowserTab

    init(tab: BrowserTab) {
        self.tab = tab
    }

    var body: some View {
        List {
            Section {
                header
            }
            .listRowBackground(Color.clear)
            notices
            bookmarks
            recentNotes
        }
    }

    private var header: some View {
        VStack(spacing: 16) {
            Text("Foldmark")
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            if tab.isPrivate {
                Text("Private tab. History and cookies are not kept.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                model.show(.address)
            } label: {
                Label("Search or enter address", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical)
    }

    @ViewBuilder private var notices: some View {
        if !model.storeNotices.isEmpty {
            Section {
                ForEach(model.storeNotices, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
            }
        }
    }

    @ViewBuilder private var bookmarks: some View {
        if !model.library.bookmarks.isEmpty {
            Section("Bookmarks") {
                ForEach(model.library.bookmarks) { page in
                    PageRow(title: page.title, url: page.url) { tab.load(page.url) }
                }
            }
        }
    }

    @ViewBuilder private var recentNotes: some View {
        let pages = Array(model.notes.pages.prefix(5))
        if !pages.isEmpty {
            Section("Recent notes") {
                ForEach(pages) { page in
                    PageRow(title: page.title, url: page.url) { tab.load(page.url) }
                }
            }
        }
    }
}

/// A page in a list: title over host.
struct PageRow: View {
    let title: String
    let url: URL
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? url.absoluteString : title).lineLimit(2)
                Text(url.host ?? url.absoluteString)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.primary)
    }
}
