import FoldCore
import SwiftUI

/// A switch for one part of a site: on shows it, off blocks it.
/// Off is immediate. On can take the countdown, which shows in the row.
struct FeatureToggle: View {
    @Environment(AppModel.self) private var model
    let id: String
    let name: String
    let detail: String

    private var left: Int? { model.loosening.remaining[id] }

    var body: some View {
        Toggle(isOn: shown) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(status + ". " + detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityIdentifier("feature-\(id)")
        .accessibilityHint("Off means blocked")
    }

    private var status: String {
        if let left { return "Allowed in \(left) s" }
        return model.features.isBanned(id) ? "Blocked" : "Allowed"
    }

    private var shown: Binding<Bool> {
        let features = model.features
        let loosening = model.loosening
        let id = self.id
        return Binding(
            // On while it waits, so the tap is seen to work.
            get: { loosening.remaining[id] != nil || !features.isBanned(id) },
            set: { value in
                if value {
                    loosening.request(id, delayed: features.delaysLoosening) {
                        features.setBanned(false, featureID: id)
                    }
                } else {
                    loosening.cancel(id)
                    features.setBanned(true, featureID: id)
                }
            }
        )
    }
}
