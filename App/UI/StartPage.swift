import FoldCore
import SwiftUI

struct StartPage: View {
    let tab: BrowserTab

    init(tab: BrowserTab) {
        self.tab = tab
    }

    var body: some View {
        StartContent(tab: tab)
            .background { StartBackground(isPrivate: tab.isPrivate) }
    }
}

/// Plain, a wash of the theme's colour, or the person's own photo.
private struct StartBackground: View {
    let isPrivate: Bool
    private var look: Look { Look.shared }

    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: Paper.radius, topTrailingRadius: Paper.radius, style: .continuous)
            .fill(Color(uiColor: .systemBackground))
            .overlay {
                if !isPrivate && look.background == .tint {
                    LinearGradient(colors: [look.theme.accent.opacity(0.30), look.theme.accent.opacity(0.04)],
                                   startPoint: .top, endPoint: .bottom)
                } else if !isPrivate && look.background == .photo, let photo = look.photo {
                    Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }
                        // Keeps words readable on any picture.
                        .overlay(Color(uiColor: .systemBackground).opacity(0.45))
                }
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: Paper.radius, topTrailingRadius: Paper.radius, style: .continuous))
            .ignoresSafeArea(edges: .bottom)
            .accessibilityHidden(true)
    }
}

/// Favorites, sites you visit often and recent notes. Shown on an empty tab and behind the address bar.
struct StartContent: View {
    @Environment(AppModel.self) private var model
    let tab: BrowserTab

    private struct Site: Identifiable {
        let id: String
        let name: String
        let url: URL
    }

    private var favorites: [Site] {
        model.library.bookmarks.prefix(12).map { page in
            Site(id: page.id.uuidString, name: page.title.isEmpty ? (page.url.shownHost ?? "") : page.title, url: page.url)
        }
    }

    private var frequent: [Site] {
        guard !tab.isPrivate else { return [] }
        let saved = Set(model.library.bookmarks.compactMap { $0.url.shownHost })
        var counts: [String: (count: Int, url: URL)] = [:]
        for page in model.library.history.prefix(500) {
            guard let host = page.url.shownHost, !saved.contains(host), SearchEngine.terms(in: page.url) == nil else { continue }
            counts[host] = ((counts[host]?.count ?? 0) + 1, counts[host]?.url ?? page.url)
        }
        return counts.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(8).compactMap { host, value in
            guard let url = URL(string: "https://" + (value.url.host ?? host)) else { return nil }
            return Site(id: host, name: siteName(host), url: url)
        }
    }

    /// "en.wikipedia.org" reads better under an icon as "Wikipedia".
    private func siteName(_ host: String) -> String {
        let parts = host.split(separator: ".")
        guard parts.count > 1 else { return host }
        return String(parts[parts.count - 2]).capitalized
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if tab.isPrivate { privateCard }
                notices
                if look.showsFavorites && !favorites.isEmpty { grid("Favorites", favorites) }
                if look.showsFrequent && !frequent.isEmpty { grid("Frequently visited", frequent) }
                if look.showsNotes { notes }
                if favorites.isEmpty && frequent.isEmpty && !tab.isPrivate { hint }
                personalize
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: model.activeFold.map { $0.lowerBound } ?? 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: model.activeFold == nil ? .center : .leading)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var look: Look { Look.shared }

    private var personalize: some View {
        Button("Personalize", systemImage: "paintpalette") { model.show(.personalize) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .font(.subheadline)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("personalize")
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private func grid(_ title: String, _ sites: [Site]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 12, alignment: .top)], spacing: 18) {
                ForEach(sites) { site in
                    Button {
                        model.go(to: site.url)
                    } label: {
                        VStack(spacing: 6) {
                            SiteIcon(url: site.url, size: 58)
                            Text(site.name)
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var notes: some View {
        let pages = Array(model.notes.pages.prefix(4))
        if !pages.isEmpty && !tab.isPrivate {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    heading("From your notebook")
                    Spacer()
                    Button("See all") {
                        model.notebookPage = nil
                        model.show(.allNotes)
                    }
                    .font(.subheadline)
                }
                VStack(spacing: 0) {
                    ForEach(pages) { page in
                        PageRow(title: page.title, url: page.url) { model.go(to: page.url) }
                            .padding(12)
                        if page.id != pages.last?.id { Divider().padding(.leading, 56) }
                    }
                }
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    @ViewBuilder private var notices: some View {
        ForEach(model.storeNotices, id: \.self) { message in
            Label(message, systemImage: "exclamationmark.triangle").font(.footnote)
        }
    }

    private var privateCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Private tab", systemImage: "hand.raised.fill").font(.headline)
            Text("Foldmark won't remember the pages you visit or your searches after you close your private tabs.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Favorites")
            Text("Sites you add from the page menu show up here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}
