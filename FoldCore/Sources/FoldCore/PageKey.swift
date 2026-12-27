import Foundation

/// Identifies a page regardless of scheme, `www.`, the mobile subdomain of a catalog site, fragment or tracking parameters.
public struct PageKey: Hashable, Codable, Sendable {
    public let value: String

    public init?(_ url: URL) {
        guard let host = HostName.webHost(of: url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let scheme = components.scheme?.lowercased() else {
            return nil
        }
        var result: String = host
        if host.contains(":") && !host.hasPrefix("[") {
            result = "[" + host + "]"
        }
        if let port = components.port {
            let isDefault: Bool = (scheme == "http" && port == 80) || (scheme == "https" && port == 443)
            if !isDefault {
                result += ":" + String(port)
            }
        }
        var path: String = PageKey.normalizeEscapes(components.percentEncodedPath)
        while path.hasSuffix("/") {
            path.removeLast()
        }
        result += path

        let isYouTube: Bool = HostName.matches(host, domain: "youtube.com") || host == "youtu.be"
        var kept: [String] = []
        if let query = components.percentEncodedQuery {
            for part in query.split(separator: "&", omittingEmptySubsequences: true) {
                let item: String = PageKey.normalizeEscapes(String(part))
                let rawName: String = String(item.prefix(while: { $0 != "=" }))
                let name: String = (rawName.removingPercentEncoding ?? rawName).lowercased()
                if !PageKey.isTracking(name, isYouTube: isYouTube) {
                    kept.append(item)
                }
            }
        }
        if !kept.isEmpty {
            kept.sort()
            result += "?" + kept.joined(separator: "&")
        }
        self.value = result
    }

    private static let trackingNames: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "igshid", "igsh",
        "mc_cid", "mc_eid", "ref_src", "ref_url", "_ga", "_gl"
    ]
    private static let youTubeNames: Set<String> = ["si", "t", "pp", "feature"]

    private static func isTracking(_ name: String, isYouTube: Bool) -> Bool {
        if name.hasPrefix("utm_") || trackingNames.contains(name) {
            return true
        }
        return isYouTube && youTubeNames.contains(name)
    }

    /// Uppercases percent escapes and decodes the ones that stand for unreserved characters.
    private static func normalizeEscapes(_ text: String) -> String {
        let bytes: [UInt8] = Array(text.utf8)
        var output: [UInt8] = []
        var index: Int = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%"), index + 2 < bytes.count,
               let high = hexValue(bytes[index + 1]), let low = hexValue(bytes[index + 2]) {
                let byte: UInt8 = high * 16 + low
                if isUnreserved(byte) {
                    output.append(byte)
                } else {
                    let digits: [UInt8] = Array("0123456789ABCDEF".utf8)
                    output.append(UInt8(ascii: "%"))
                    output.append(digits[Int(high)])
                    output.append(digits[Int(low)])
                }
                index += 3
            } else {
                output.append(bytes[index])
                index += 1
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return byte - UInt8(ascii: "A") + 10
        default: return nil
        }
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            return true
        default:
            return false
        }
    }
}
