import FoldCore
import Foundation
import Observation

enum Panel: String, CaseIterable, Identifiable {
    case notes, assistant, focus
    var id: String { rawValue }
    var title: String {
        switch self {
        case .notes: return "Notes"
        case .assistant: return "Assistant"
        case .focus: return "Focus"
        }
    }
}

/// Full screens presented as sheets.
enum AppScreen: String, Identifiable {
    case address, tabs, library, settings, allNotes
    var id: String { rawValue }
}

struct NoteDraft: Identifiable {
    let id = UUID()
    var anchor: TextAnchor?
    let url: URL
    let title: String
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()
    static let isDemo: Bool = ProcessInfo.processInfo.arguments.contains("-demo")

    let notes: NoteStore
    let features: FeatureStore
    let library: LibraryStore
    let tabs: TabStore
    let assistant: PageAssistant

    var panel: Panel?
    /// A note being written. The editor's state lives here so that folding the phone keeps it.
    var noteDraft: NoteDraft? {
        didSet {
            guard noteDraft != nil else { return }
            editingNoteID = nil
            noteText = ""
            noteColor = .yellow
            draftIsPrivate = tabs.selected.isPrivate
        }
    }
    private(set) var editingNoteID: UUID?
    var noteText = ""
    var noteColor: HighlightColor = .yellow
    private(set) var draftIsPrivate = false
    var screen: AppScreen?
    /// The note whose highlight was tapped on the page.
    var focusedNoteID: UUID?
    /// Set by the root view from the horizontal size class.
    var isCompactLayout = true
    var searchEngine: SearchEngine {
        didSet {
            if !AppModel.isDemo { UserDefaults.standard.set(searchEngine.rawValue, forKey: "searchEngine") }
        }
    }

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let sessionURL: URL?

    private init() {
        let demo = AppModel.isDemo
        let folder = demo ? nil : AppModel.makeFolder()
        let notes = NoteStore(fileURL: folder?.appendingPathComponent("notes.json"))
        let features = FeatureStore(fileURL: folder?.appendingPathComponent("features.json"))
        let library = LibraryStore(fileURL: folder?.appendingPathComponent("library.json"))
        var sessionURL = folder?.appendingPathComponent("session.json")
        let context = BrowserContext(notes: notes, features: features, library: library)

        var session: TabSession?
        if let file = sessionURL, FileManager.default.fileExists(atPath: file.path) {
            if let data = try? Data(contentsOf: file) {
                session = try? JSONDecoder().decode(TabSession.self, from: data)
                if session == nil {
                    // Keep the damaged file rather than saving over it.
                    let aside = file.appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970))")
                    try? FileManager.default.moveItem(at: file, to: aside)
                }
            } else {
                // Unreadable for now: leave it alone.
                sessionURL = nil
            }
        }

        self.notes = notes
        self.features = features
        self.library = library
        self.sessionURL = sessionURL
        self.tabs = TabStore(context: context, session: session)
        self.assistant = PageAssistant()
        let stored = demo ? nil : UserDefaults.standard.string(forKey: "searchEngine")
        self.searchEngine = stored.flatMap { SearchEngine(rawValue: $0) } ?? .duckDuckGo

        context.onSessionChange = { [weak self] in self?.scheduleSave() }
        context.onHighlightTapped = { [weak self] noteID in
            self?.focusedNoteID = noteID
            self?.panel = .notes
        }
        context.blocker.start()

        if demo {
            Demo.addNotes(to: notes)
            openDemoScreen()
        }
    }

    /// `-screen <name>` picks what a demo launch shows. The sample page is the default.
    private func openDemoScreen() {
        let arguments = ProcessInfo.processInfo.arguments
        var name = "page"
        if let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count {
            name = arguments[index + 1]
        }
        if name == "start" { return }
        if name == "blocked" {
            features.blockHost(Demo.blockedURL.host ?? "")
            tabs.selected.load(Demo.blockedURL)
            return
        }
        tabs.selected.load(Demo.sampleURL)
        switch name {
        case "notes": panel = .notes
        case "assistant": panel = .assistant
        case "focus":
            // No countdown here, so a switch changes as soon as it is tapped.
            features.delaysLoosening = false
            panel = .focus
        case "tabs": screen = .tabs
        default: break
        }
    }

    func open(_ url: URL, inNewTab: Bool) {
        screen = nil
        if inNewTab {
            tabs.newTab(url: url, isPrivate: false, select: true)
        } else {
            tabs.selected.load(url)
        }
    }

    /// Shows a full screen. The panel closes first so only one sheet is ever up.
    func show(_ screen: AppScreen) {
        if isCompactLayout { panel = nil }
        self.screen = screen
    }

    var isEditingNote: Bool { noteDraft != nil || editingNoteID != nil }

    func edit(_ note: Note) {
        noteDraft = nil
        noteText = note.text
        noteColor = note.color
        editingNoteID = note.id
    }

    func endNoteEditing() {
        noteDraft = nil
        editingNoteID = nil
        noteText = ""
    }

    /// Anything the person should know about saving and loading.
    var storeNotices: [String] {
        let all = [notes.loadNotice, notes.saveError, features.loadNotice, features.saveError,
                   library.loadNotice, library.saveError]
        var seen: [String] = []
        for case let message? in all where !seen.contains(message) {
            seen.append(message)
        }
        return seen
    }

    func togglePanel(_ value: Panel) {
        panel = (panel == value) ? nil : value
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard let sessionURL else { return }
        guard let data = try? JSONEncoder().encode(tabs.session) else { return }
        try? data.write(to: sessionURL, options: .atomic)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            if Task.isCancelled { return }
            self?.saveNow()
        }
    }

    private static func makeFolder() -> URL? {
        let manager = FileManager.default
        guard let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent("Foldmark", isDirectory: true)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
