import PhotosUI
import SwiftUI

/// Colours, light and dark, the start page and how the open phone is laid out.
struct PersonalizeSections: View {
    @State private var picked: PhotosPickerItem?
    @State private var photoFailed = false

    var body: some View {
        @Bindable var look = Look.shared
        Section("Appearance") {
            Picker("Appearance", selection: $look.appearance) {
                ForEach(Look.Appearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("appearance")
            themes
        }
        Section("Start page") {
            Picker("Background", selection: background) {
                ForEach(Look.Background.allCases) { value in
                    if value != .photo || look.photo != nil { Text(value.title).tag(value) }
                }
            }
            PhotosPicker(selection: $picked, matching: .images) {
                Label(look.photo == nil ? "Choose a photo" : "Change photo", systemImage: "photo")
            }
            if look.photo != nil {
                Button("Remove photo", systemImage: "trash", role: .destructive) { look.removePhoto() }
            }
            if photoFailed { Text("That photo couldn't be used.").font(.footnote).foregroundStyle(.secondary) }
            Toggle("Favorites", isOn: $look.showsFavorites)
            Toggle("Frequently visited", isOn: $look.showsFrequent)
            Toggle("From your notebook", isOn: $look.showsNotes)
        }
        .onChange(of: picked) { load() }
        Section {
            Toggle("Tab bar", isOn: $look.showsTabStrip)
            Picker("Page and notebook", selection: $look.split) {
                Text("Wide notebook").tag(Look.splits[0])
                Text("Even, on the fold").tag(Look.splits[1])
                Text("Wide page").tag(Look.splits[2])
            }
        } header: {
            Text("When the phone is open")
        } footer: {
            Text("You can also drag the handle between the page and the notebook.")
        }
    }

    private var background: Binding<Look.Background> {
        Binding(get: { Look.shared.background }, set: { Look.shared.background = $0 })
    }

    private var themes: some View {
        HStack(spacing: 0) {
            ForEach(Look.Theme.allCases) { theme in
                let selected = Look.shared.theme == theme
                Button { Look.shared.theme = theme } label: {
                    VStack(spacing: 6) {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 32, height: 32)
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark").font(.footnote.weight(.bold))
                                        .foregroundStyle(Color(uiColor: .systemBackground))
                                }
                            }
                        Text(theme.title).font(.caption2).foregroundStyle(selected ? .primary : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.title)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("theme-\(theme.rawValue)")
            }
        }
        .padding(.vertical, 4)
    }

    private func load() {
        guard let item = picked else { return }
        photoFailed = false
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            var done = false
            if let data { done = await Look.shared.setPhoto(data) }
            photoFailed = !done
            picked = nil
        }
    }
}

struct PersonalizeScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { PersonalizeSections() }
                .navigationTitle("Personalize")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}
