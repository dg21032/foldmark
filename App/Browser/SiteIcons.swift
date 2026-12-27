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
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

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
            for url in candidates where url.scheme == "https" {
                if let image = await load(url) {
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

    private func load(_ url: URL) async -> UIImage? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_000_000,
              let image = UIImage(data: data), image.size.width * image.scale >= 24 else { return nil }
        return await image.byPreparingThumbnail(ofSize: CGSize(width: 120, height: 120)) ?? image
    }

    private func save(_ image: UIImage, for host: String) {
        images[host] = image
        if let folder, let data = image.pngData() {
            try? data.write(to: folder.appendingPathComponent(host + ".png"), options: .atomic)
        }
    }
}
