// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/
//
// Adapted from Firefox for iOS (DataSchemePolicyDecider, HTTPSchemePolicyDecider, PopupThrottler).
// Changes: the decider chain is folded into plain functions, javascript: popups and internal URLs are
// not allowed, and the throttler keeps one record per popup type in a dictionary.

import Foundation

enum URLPolicy {
    /// Data URLs that may be opened as a top-level page.
    static func allowsDataURL(_ url: URL) -> Bool {
        let value = url.absoluteString.lowercased()
        if value.hasPrefix("data:image/") && !value.hasPrefix("data:image/svg+xml") { return true }
        let prefixes = ["data:video/", "data:application/pdf", "data:application/json",
                        "data:;base64,", "data:,", "data:text/plain,", "data:text/plain;"]
        return prefixes.contains { value.hasPrefix($0) }
    }

    static func allowsPopup(_ url: URL?) -> Bool {
        guard let url, !url.absoluteString.isEmpty else { return true }
        guard let scheme = url.scheme?.lowercased() else { return false }
        if ["http", "https", "about", "blob"].contains(scheme) { return true }
        return scheme == "data" && allowsDataURL(url)
    }
}

enum PopupType {
    case alert, popupWindow, externalScheme

    var maxPopupThreshold: Int {
        switch self {
        case .alert: return 5
        case .popupWindow: return 2
        case .externalScheme: return 2
        }
    }

    var resetTime: TimeInterval {
        switch self {
        case .alert: return 20
        case .popupWindow: return 2
        case .externalScheme: return 10
        }
    }
}

/// Limits how many alerts, windows and app launches a page can ask for in a short time.
final class PopupThrottler {
    private var counts: [PopupType: Int] = [:]
    private var starts: [PopupType: Date] = [:]

    /// True when another one may be shown; records it.
    func take(_ type: PopupType) -> Bool {
        let now = Date()
        if let start = starts[type], now.timeIntervalSince(start) < type.resetTime {
            let count = counts[type] ?? 0
            guard count < type.maxPopupThreshold else { return false }
            counts[type] = count + 1
        } else {
            starts[type] = now
            counts[type] = 1
        }
        return true
    }
}
