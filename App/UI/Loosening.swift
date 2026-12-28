import FoldCore
import SwiftUI

/// Changes that make a site less restricted, each waiting out its countdown.
/// They live here, outside any panel, so closing or folding doesn't lose one.
@MainActor @Observable
final class Loosening {
    /// Seconds left for each waiting change.
    private(set) var remaining: [String: Int] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    /// Applies right away when the delay is off.
    func request(_ key: String, delayed: Bool, apply: @escaping @MainActor () -> Void) {
        guard delayed else {
            cancel(key)
            apply()
            return
        }
        guard tasks[key] == nil else { return }
        let end = Date().addingTimeInterval(FeatureStore.loosenDelay)
        remaining[key] = Int(FeatureStore.loosenDelay.rounded(.up))
        tasks[key] = Task { [weak self] in
            while Date() < end {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled, let self else { return }
                let left = max(1, Int(end.timeIntervalSinceNow.rounded(.up)))
                if self.remaining[key] != left { self.remaining[key] = left }
            }
            guard !Task.isCancelled, let self else { return }
            self.tasks[key] = nil
            self.remaining[key] = nil
            apply()
        }
    }

    func cancel(_ key: String) {
        tasks.removeValue(forKey: key)?.cancel()
        remaining[key] = nil
    }

    /// Leaving the app doesn't count as waiting.
    func cancelAll() {
        for key in Array(tasks.keys) { cancel(key) }
    }
}

/// A button for such a change. While it waits, it counts down and a tap cancels it.
struct LooseningButton: View {
    @Environment(AppModel.self) private var model
    let title: String
    var symbol: String?
    let key: String
    let apply: @MainActor () -> Void

    var body: some View {
        let left = model.loosening.remaining[key]
        Button {
            if left != nil {
                model.loosening.cancel(key)
            } else {
                model.loosening.request(key, delayed: model.features.delaysLoosening, apply: apply)
            }
        } label: {
            let text = left.map { "\(title) in \($0) s. Tap to cancel." } ?? title
            if let symbol { Label(text, systemImage: left == nil ? symbol : "hourglass") } else { Text(text) }
        }
        .monospacedDigit()
    }
}
