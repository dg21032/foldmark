import FoldCore
import SwiftUI

/// A switch for one ban. Turning a ban on is immediate; turning it off can take the countdown.
struct BanToggle: View {
    @Environment(AppModel.self) private var model
    let featureID: String
    let name: String
    let detail: String
    @Binding var pending: Loosening?

    init(featureID: String, name: String, detail: String, pending: Binding<Loosening?>) {
        self.featureID = featureID
        self.name = name
        self.detail = detail
        _pending = pending
    }

    var body: some View {
        Toggle(isOn: banned) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityHint("On means blocked")
    }

    private var banned: Binding<Bool> {
        let features = model.features
        let id = featureID
        return Binding(
            get: { features.isBanned(id) },
            set: { value in
                if value {
                    features.setBanned(true, featureID: id)
                } else {
                    Loosening.request("Allow \(name)", pending: $pending) {
                        features.setBanned(false, featureID: id)
                    }
                }
            }
        )
    }
}
