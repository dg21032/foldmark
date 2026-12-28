import Foundation
import Observation
import UIKit
import WebKit

/// Icons of sites that were visited, kept in the caches folder. Private tabs never add any.
@MainActor @Observable
final class SiteIcons {
    static let shared = SiteIcons()

    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private let folder: URL?
    /// No cookies, so an icon can't tie one site's visit to another's.
    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    private init() {
        guard !AppModel.isDemo,
              let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            folder = nil
            return
        }
        let folder = caches.appendingPathComponent("SiteIcons", isDirectory: true)
        self.folder = folder
        Task { [weak self] in
            let found = await Task.detached(priority: .utility) { () -> [String: UIImage] in
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                var images: [String: UIImage] = [:]
                for file in files where file.pathExtension == "png" {
                    images[file.deletingPathExtension().lastPathComponent] = UIImage(contentsOfFile: file.path)
                }
                return images
            }.value
            self?.images.merge(found) { current, _ in current }
        }
    }

    func capture(from webView: WKWebView) {
        guard folder != nil, let page = webView.url, page.scheme == "https", let host = page.shownHost,
              host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }),
              images[host] == nil, asked.insert(host).inserted else { return }
        let script = """
        const links = [...document.querySelectorAll('link[rel~="apple-touch-icon"], link[rel~="apple-touch-icon-precomposed"], link[rel~="icon"]')];
        const size = (l) => l.rel.includes("apple") ? 1000 : parseInt(l.sizes?.value) || 0;
        return links.sort((a, b) => size(b) - size(a)).slice(0, 3).map((l) => l.href);
        """
        Task {
            let result = try? await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: PageScripts.world)
            var candidates = (result as? [String] ?? []).compactMap { URL(string: $0) }
            for path in ["/apple-touch-icon.png", "/favicon.ico"] {
                if let url = URL(string: path, relativeTo: page)?.absoluteURL { candidates.append(url) }
            }
            for url in candidates.prefix(5) where SiteIcons.isPublic(url) {
                if let image = await SiteIcons.load(url) {
                    save(image, for: host)
                    return
                }
            }
        }
    }

    func clear() {
        images = [:]
        asked = []
        if let folder {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// The page chooses the address, so nothing on the local network is asked for.
    nonisolated static func isPublic(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), host.contains("."), !host.contains(":"),
              !host.hasSuffix(".local"), !host.hasSuffix(".internal"), !host.hasSuffix(".home.arpa"),
              let last = host.split(separator: ".").last, last.contains(where: { $0.isLetter }) else { return false }
        return true
    }

    nonisolated private static func load(_ url: URL) async -> UIImage? {
        let limit = 500_000
        guard let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= Int64(limit),
              let final = response.url, isPublic(final) else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { return nil }
            }
        } catch {
            return nil
        }
        guard let image = UIImage(data: data), image.size.width * image.scale >= 24 else { return nil }
        return await image.byPreparingThumbnail(ofSize: CGSize(width: 120, height: 120))
    }

    private func save(_ image: UIImage, for host: String) {
        images[host] = image
        if let folder, let data = image.pngData() {
            try? data.write(to: folder.appendingPathComponent(host + ".png"), options: .atomic)
        }
    }
}
