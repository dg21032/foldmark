import FoldCore
import Observation
import SwiftUI
import UIKit

/// How the browser looks: light or dark, colour, start page and page size. Set by the person, kept on the device.
@MainActor @Observable
final class Look {
    static let shared = Look()

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String {
            switch self {
            case .system: return "Automatic"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
        var symbol: String {
            switch self {
            case .system: return "circle.lefthalf.filled"
            case .light: return "sun.max"
            case .dark: return "moon"
            }
        }
        var style: UIUserInterfaceStyle {
            switch self {
            case .system: return .unspecified
            case .light: return .light
            case .dark: return .dark
            }
        }
    }

    /// Each theme colours the frame around the page and everything that can be tapped.
    enum Theme: String, CaseIterable, Identifiable {
        case slate, ocean, forest, sand, rose, violet
        var id: String { rawValue }
        var title: String { rawValue.capitalized }

        private var hue: CGFloat {
            switch self {
            case .slate: return 0.60
            case .ocean: return 0.53
            case .forest: return 0.40
            case .sand: return 0.09
            case .rose: return 0.96
            case .violet: return 0.72
            }
        }

        var accent: Color {
            if self == .slate { return Color("AccentColor") }
            let hue = self.hue
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(hue: hue, saturation: 0.45, brightness: 0.92, alpha: 1)
                    : UIColor(hue: hue, saturation: 0.80, brightness: 0.50, alpha: 1)
            })
        }

        var frame: Color {
            let hue = self.hue
            let strength: CGFloat = self == .slate ? 0.03 : 0.13
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(hue: hue, saturation: strength * 3, brightness: self == .slate ? 0.12 : 0.17, alpha: 1)
                    : UIColor(hue: hue, saturation: strength, brightness: 0.92, alpha: 1)
            })
        }
    }

    enum Background: String, CaseIterable, Identifiable {
        case plain, tint, photo
        var id: String { rawValue }
        var title: String {
            switch self {
            case .plain: return "Plain"
            case .tint: return "Theme color"
            case .photo: return "Photo"
            }
        }
    }

    var appearance: Appearance { didSet { keep(appearance.rawValue, "look.appearance"); applyAppearance() } }
    var theme: Theme { didSet { keep(theme.rawValue, "look.theme") } }
    var background: Background { didSet { keep(background.rawValue, "look.background") } }
    var showsFavorites: Bool { didSet { keep(showsFavorites, "look.favorites") } }
    var showsFrequent: Bool { didSet { keep(showsFrequent, "look.frequent") } }
    var showsNotes: Bool { didSet { keep(showsNotes, "look.notes") } }
    var showsTabStrip: Bool { didSet { keep(showsTabStrip, "look.tabStrip") } }
    /// The page's share of the open phone. A half puts the edge of the notebook on the fold.
    var split: Double { didSet { keep(split, "look.split") } }
    private(set) var photo: UIImage?
    /// Page size by site.
    private var zoom: [String: Double] { didSet { keep(zoom, "look.zoom") } }

    static let zoomSteps: [Double] = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]
    static let splits: [Double] = [0.34, 0.5, 0.66]

    private init() {
        let saved = AppModel.isDemo ? nil : UserDefaults.standard
        func flag(_ key: String) -> Bool { saved?.object(forKey: key) as? Bool ?? true }
        appearance = saved?.string(forKey: "look.appearance").flatMap(Appearance.init(rawValue:)) ?? .system
        theme = saved?.string(forKey: "look.theme").flatMap(Theme.init(rawValue:)) ?? .slate
        background = saved?.string(forKey: "look.background").flatMap(Background.init(rawValue:)) ?? .plain
        showsFavorites = flag("look.favorites")
        showsFrequent = flag("look.frequent")
        showsNotes = flag("look.notes")
        showsTabStrip = flag("look.tabStrip")
        let share = saved?.object(forKey: "look.split") as? Double ?? 0.5
        split = Look.splits.contains(share) ? share : 0.5
        zoom = saved?.dictionary(forKey: "look.zoom") as? [String: Double] ?? [:]
        if !AppModel.isDemo { photo = UIImage(contentsOfFile: Look.photoFile.path) }
        if background == .photo && photo == nil { background = .plain }
        let arguments = ProcessInfo.processInfo.arguments
        if AppModel.isDemo, let index = arguments.firstIndex(of: "-theme"), index + 1 < arguments.count {
            theme = Theme(rawValue: arguments[index + 1]) ?? .slate
            background = .tint
        }
    }

    private func keep(_ value: Any, _ key: String) {
        if !AppModel.isDemo { UserDefaults.standard.set(value, forKey: key) }
    }

    /// Set on the windows, so sheets, menus, the keyboard and web pages all follow.
    func applyAppearance() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = appearance.style }
        }
    }

    // MARK: Page size

    func zoom(for url: URL?) -> Double {
        guard let host = url?.shownHost else { return 1 }
        return zoom[host] ?? 1
    }

    /// One step up or down, or back to normal with 0.
    func stepZoom(_ direction: Int, for url: URL?) {
        guard let host = url?.shownHost else { return }
        let steps = Look.zoomSteps
        let index = steps.firstIndex(of: zoom(for: url)) ?? 3
        let next = direction == 0 ? 1 : steps[min(max(index + direction, 0), steps.count - 1)]
        zoom[host] = next == 1 ? nil : next
    }

    func clearZoom() { zoom = [:] }

    // MARK: Photo

    private static var photoFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("start-photo.jpg")
    }

    /// Keeps a copy no larger than the screen needs. Returns false when the picture can't be read.
    func setPhoto(_ data: Data) async -> Bool {
        guard let image = UIImage(data: data) else { return false }
        let scale = min(1, 2000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        guard let small = await image.byPreparingThumbnail(ofSize: size) else { return false }
        if !AppModel.isDemo {
            let folder = Look.photoFile.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let jpeg = small.jpegData(compressionQuality: 0.85),
                  (try? jpeg.write(to: Look.photoFile, options: .atomic)) != nil else { return false }
        }
        photo = small
        background = .photo
        return true
    }

    func removePhoto() {
        try? FileManager.default.removeItem(at: Look.photoFile)
        photo = nil
        background = .plain
    }
}
