import FoldCore
import Foundation
import WebKit

/// The isolated world and the scripts that run in it.
@MainActor
enum PageScripts {
    static let world = WKContentWorld.world(name: "Foldmark")
    static let handlerName = "foldmark"

    static let source: String? = {
        guard let url = Bundle.main.url(forResource: "foldmark", withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }()

    static func install(on controller: WKUserContentController, config: RuleConfig) {
        controller.removeAllUserScripts()
        guard let source else { return }
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true, in: world))
        controller.addUserScript(WKUserScript(source: "Foldmark.rules.set(\(config.json))",
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true, in: world))
    }

    /// Turns a JavaScript result into a Swift value, or nil when the shape is wrong.
    static func decode<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Keeps `WKUserContentController`, which retains its handlers, from retaining the tab.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var tab: BrowserTab?

    init(tab: BrowserTab) {
        self.tab = tab
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == PageScripts.handlerName, message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        tab?.receive(type: type, body: body)
    }
}
