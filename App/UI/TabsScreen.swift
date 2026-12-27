import SwiftUI

struct TabsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    grid(model.tabs.tabs.filter { !$0.isPrivate })
                    privateSection
                }
                .padding()
            }
            .navigationTitle("Tabs")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { items }
        }
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("New tab", systemImage: "plus") { newTab(isPrivate: false) }
                .accessibilityIdentifier("newTab")
        }
        ToolbarItem(placement: .primaryAction) {
            Button("New private tab", systemImage: "hand.raised") { newTab(isPrivate: true) }
        }
    }

    @ViewBuilder private var privateSection: some View {
        let hidden = model.tabs.tabs.filter { $0.isPrivate }
        if !hidden.isEmpty {
            Text("Private").font(.headline).accessibilityAddTraits(.isHeader)
            grid(hidden)
        }
    }

    private func grid(_ tabs: [BrowserTab]) -> some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(tabs) { tab in
                TabCard(tab: tab, selected: tab.id == model.tabs.selectedID) {
                    model.tabs.select(tab.id)
                    dismiss()
                }
            }
        }
    }

    private func newTab(isPrivate: Bool) {
        model.tabs.newTab(url: nil, isPrivate: isPrivate, select: true)
        dismiss()
    }
}

private struct TabCard: View {
    let tab: BrowserTab
    let selected: Bool
    let open: () -> Void

    private var title: String {
        if !tab.title.isEmpty { return tab.title }
        return tab.url?.host ?? "New tab"
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: open) { face }
                .buttonStyle(.plain)
            Button("Close \(title)", systemImage: "xmark.circle.fill") {
                AppModel.shared.tabs.close(tab.id)
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
        }
    }

    private var face: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).lineLimit(3).padding(.trailing, 28)
            Spacer(minLength: 0)
            Text(tab.url?.host ?? "Start page")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(selected ? Color("AccentColor") : Color.clear, lineWidth: 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
