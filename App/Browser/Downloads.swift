import Foundation
import WebKit

/// Saves downloads to Documents. Shared, so a download outlives the tab that started it.
@MainActor
final class Downloads: NSObject, WKDownloadDelegate {
    static let shared = Downloads()
    private var destinations: [ObjectIdentifier: URL] = [:]
    private var active: [ObjectIdentifier: WKDownload] = [:]

    func start(_ download: WKDownload) {
        active[ObjectIdentifier(download)] = download
        download.delegate = self
    }

    static func sanitised(_ name: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        var clean = name.components(separatedBy: banned).joined(separator: "-")
        clean = clean.trimmingCharacters(in: .whitespaces)
        while clean.hasPrefix(".") { clean.removeFirst() }
        if clean.isEmpty { return "download" }
        let ext = String((clean as NSString).pathExtension.prefix(12))
        var stem = (clean as NSString).deletingPathExtension
        while stem.utf8.count > 180 { stem.removeLast() }
        return ext.isEmpty ? stem : "\(stem).\(ext)"
    }

    private func freeURL(for name: String) -> URL? {
        let manager = FileManager.default
        guard let folder = manager.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let clean = Downloads.sanitised(name)
        let ext = (clean as NSString).pathExtension
        let stem = (clean as NSString).deletingPathExtension
        var candidate = folder.appendingPathComponent(clean)
        var number = 2
        while manager.fileExists(atPath: candidate.path) || destinations.values.contains(candidate) {
            let next = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            candidate = folder.appendingPathComponent(next)
            number += 1
        }
        return candidate
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let key = ObjectIdentifier(download)
        let source = response.url ?? download.originalRequest?.url
        let site = source?.shownHost ?? "This page"
        let name = Downloads.sanitised(suggestedFilename)
        let agreed = await Dialogs.confirm(title: "Download file?", message: "\(name) from \(site)",
                                           action: "Download", window: nil)
        let url = agreed ? freeURL(for: name) : nil
        if let url {
            destinations[key] = url
        } else {
            active[key] = nil
        }
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        let file = destinations.removeValue(forKey: key)
        active[key] = nil
        if let file { Dialogs.share([file], window: nil) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        active[key] = nil
        // A declined download also ends here; only report ones that were accepted.
        guard destinations.removeValue(forKey: key) != nil else { return }
        Task {
            await Dialogs.alert(title: "Download failed", message: error.localizedDescription, window: nil)
        }
    }
}
