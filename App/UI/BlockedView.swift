import FoldCore
import SwiftUI

struct BlockedView: View {
    let tab: BrowserTab

    private var message: String {
        switch tab.verdict {
        case .allow: return ""
        case .siteBlocked(let host): return "You blocked \(host)."
        case .featureBlocked(_, let name, _): return "\(name) is turned off for this site."
        }
    }

    var body: some View {
        ContentUnavailableView {
            Label("Blocked", systemImage: "eye.slash")
        } description: {
            Text(message)
        } actions: {
            Button("Go back") { tab.goBack() }
                .buttonStyle(.borderedProminent)
            Button("Focus settings") { AppModel.shared.panel = .focus }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blocked")
    }
}
