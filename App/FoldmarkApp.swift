import SwiftUI

@main
struct FoldmarkApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            BrowserScreen()
                .environment(model)
                .tint(Look.shared.theme.accent)
                .onAppear { Look.shared.applyAppearance() }
                .onOpenURL { open($0) }
                .onChange(of: phase) {
                    guard phase == .background else { return }
                    model.loosening.cancelAll()
                    model.saveNow()
                }
        }
    }

    /// Accepts `foldmark://open?url=…` and web links. Nothing but http and https gets through.
    private func open(_ incoming: URL) {
        var target = incoming
        if incoming.scheme?.lowercased() == "foldmark" {
            guard incoming.host == "open",
                  let parts = URLComponents(url: incoming, resolvingAgainstBaseURL: false),
                  let value = parts.queryItems?.first(where: { $0.name == "url" })?.value,
                  let decoded = URL(string: value) else { return }
            target = decoded
        }
        guard let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        model.open(target, inNewTab: model.tabs.selected.url != nil)
    }
}
