import FoldCore
import SwiftUI

/// A change that makes a site less restricted, waiting out the countdown.
struct Loosening: Identifiable {
    let id = UUID()
    let title: String
    let apply: @MainActor () -> Void

    /// Applies right away when the delay is off; otherwise hands back a request to show.
    @MainActor
    static func request(_ title: String, pending: Binding<Loosening?>, apply: @escaping @MainActor () -> Void) {
        if AppModel.shared.features.delaysLoosening {
            pending.wrappedValue = Loosening(title: title, apply: apply)
        } else {
            apply()
        }
    }
}

struct CountdownSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let change: Loosening
    @State private var remaining = Int(FeatureStore.loosenDelay.rounded(.up))

    init(change: Loosening) {
        self.change = change
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(change.title).font(.headline).multilineTextAlignment(.center)
            Text("\(remaining)")
                .font(.system(.largeTitle, design: .serif))
                .monospacedDigit()
                .accessibilityLabel("\(remaining) seconds left")
            Text("This applies when the countdown ends.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Cancel") { dismiss() }
                .buttonStyle(.bordered)
        }
        .padding()
        .presentationDetents([.medium])
        .task { await count() }
        .onChange(of: phase) {
            if phase == .background { dismiss() }
        }
    }

    private func count() async {
        let end = Date().addingTimeInterval(FeatureStore.loosenDelay)
        while Date() < end {
            remaining = Int(end.timeIntervalSinceNow.rounded(.up))
            do {
                try await Task.sleep(nanoseconds: 200_000_000)
            } catch {
                return
            }
        }
        guard !Task.isCancelled, phase != .background else { return }
        change.apply()
        dismiss()
    }
}
