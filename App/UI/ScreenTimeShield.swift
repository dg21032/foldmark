import ScreenTime
import SwiftUI

/// Apple's own "Restricted" and "Time Limit" screens for websites. A web view only gets them by itself
/// on a child's phone; for everyone else the browser has to report the page and show them.
struct ScreenTimeShield: UIViewControllerRepresentable {
    let tab: BrowserTab
    let url: URL

    func makeUIViewController(context: Context) -> ScreenTimeHost {
        ScreenTimeHost(tab: tab)
    }

    func updateUIViewController(_ host: ScreenTimeHost, context: Context) {
        host.show(url)
    }

    static func dismantleUIViewController(_ host: ScreenTimeHost, coordinator: ()) {
        host.stop()
    }
}

final class ScreenTimeHost: UIViewController {
    private let shield = STWebpageController()
    private weak var tab: BrowserTab?
    private var observation: NSKeyValueObservation?

    init(tab: BrowserTab) {
        self.tab = tab
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        // Private pages stay out of the usage report. They are still blocked.
        shield.suppressUsageRecording = tab?.isPrivate ?? true
        addChild(shield)
        shield.view.frame = view.bounds
        shield.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(shield.view)
        shield.didMove(toParent: self)
        observation = shield.observe(\.urlIsBlocked, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in self?.update() }
        }
    }

    func show(_ url: URL) {
        loadViewIfNeeded()
        if shield.url != url { shield.url = url }
    }

    /// The page is off screen, so its time stops counting.
    func stop() {
        observation = nil
        shield.url = nil
    }

    private func update() {
        guard observation != nil else { return }
        tab?.setBlockedByScreenTime(shield.urlIsBlocked)
    }
}
