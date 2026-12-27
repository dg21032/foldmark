// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/
//
// Adapted from Firefox for iOS (JavaScriptAlerts). Changes: alerts are plain UIAlertControllers
// answered through async functions; a reply object answers exactly once, with a fallback when the
// alert goes away without a button being tapped.

import UIKit

private final class Reply<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, Never>?
    private let fallback: Value

    init(_ continuation: CheckedContinuation<Value, Never>, fallback: Value) {
        self.continuation = continuation
        self.fallback = fallback
    }

    func send(_ value: Value) {
        continuation?.resume(returning: value)
        continuation = nil
    }

    deinit {
        continuation?.resume(returning: fallback)
    }
}

struct Login: Sendable {
    let user: String
    let password: String
}

@MainActor
enum Dialogs {
    /// The controller that can present right now.
    static func presenter(in window: UIWindow?) -> UIViewController? {
        let fallback = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var controller = (window ?? fallback)?.rootViewController
        while let next = controller?.presentedViewController, !next.isBeingDismissed {
            controller = next
        }
        return controller
    }

    static func alert(title: String, message: String, window: UIWindow?) async {
        guard let presenter = presenter(in: window) else { return }
        _ = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let reply = Reply(continuation, fallback: false)
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in reply.send(true) })
            presenter.present(alert, animated: true)
        }
    }

    static func confirm(title: String, message: String, action: String, window: UIWindow?) async -> Bool {
        guard let presenter = presenter(in: window) else { return false }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let reply = Reply(continuation, fallback: false)
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply.send(false) })
            alert.addAction(UIAlertAction(title: action, style: .default) { _ in reply.send(true) })
            presenter.present(alert, animated: true)
        }
    }

    static func prompt(title: String, message: String, initial: String?, window: UIWindow?) async -> String? {
        guard let presenter = presenter(in: window) else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let reply = Reply<String?>(continuation, fallback: nil)
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addTextField { $0.text = initial }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply.send(nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                reply.send(alert?.textFields?.first?.text ?? "")
            })
            presenter.present(alert, animated: true)
        }
    }

    static func login(host: String, window: UIWindow?) async -> Login? {
        guard let presenter = presenter(in: window) else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Login?, Never>) in
            let reply = Reply<Login?>(continuation, fallback: nil)
            let alert = UIAlertController(title: "Sign in to \(host)", message: nil, preferredStyle: .alert)
            alert.addTextField { field in
                field.placeholder = "User name"
                field.textContentType = .username
                field.autocapitalizationType = .none
                field.autocorrectionType = .no
            }
            alert.addTextField { field in
                field.placeholder = "Password"
                field.textContentType = .password
                field.isSecureTextEntry = true
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply.send(nil) })
            alert.addAction(UIAlertAction(title: "Sign in", style: .default) { [weak alert] _ in
                let fields = alert?.textFields ?? []
                guard fields.count == 2 else { return reply.send(nil) }
                reply.send(Login(user: fields[0].text ?? "", password: fields[1].text ?? ""))
            })
            presenter.present(alert, animated: true)
        }
    }

    static func share(_ items: [Any], window: UIWindow?) {
        guard let presenter = presenter(in: window) else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = presenter.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                                 y: presenter.view.bounds.midY, width: 1, height: 1)
        presenter.present(sheet, animated: true)
    }
}
