import FoldCore
import Foundation
import Observation
import UIKit

enum Panel: String, CaseIterable, Identifiable {
    case notebook, focus, library
    var id: String { rawValue }
    var title: String {
        switch self {
        case .notebook: return "Notebook"
        case .focus: return "Blocking"
        case .library: return "Library"
        }
    }
}

/// Full screens presented as sheets.
enum AppScreen: String, Identifiable {
    case tabs, settings, allNotes, personalize
    var id: String { rawValue }
}

struct NoteDraft: Identifiable {
    let id = UUID()
    var anchor: TextAnchor?
    let url: URL
    let title: String
    var section: UUID?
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
    let loosening = Loosening()

    var panel: Panel?
    /// A note being written. The editor's state lives here so that folding the phone keeps it.
    var noteDraft: NoteDraft? {
        didSet {
            guard noteDraft != nil else { return }
            editingNoteID = nil
            noteText = ""
            noteColor = .yellow
            noteSection = noteDraft?.section
            draftIsPrivate = tabs.selected.isPrivate
        }
    }
    private(set) var editingNoteID: UUID?
    var noteText = ""
    var noteSection: UUID?
    /// A comment being written. Here so that folding the phone keeps it.
    var commentingNoteID: UUID? { didSet { if commentingNoteID != oldValue { commentText = "" } } }
    var commentText = ""
    /// The last note deleted, for Undo.
    private(set) var deletedNote: Note?
    /// The full notebook: what is searched for, which page is open, and which folders are shut.
    var notebookQuery = ""
    var notebookPage: PageKey?
    var shutFolders: Set<String> {
        didSet { if !AppModel.isDemo { UserDefaults.standard.set(Array(shutFolders), forKey: "shutFolders") } }
    }
    /// Whether the notebook lists pages by site and topic, or by folder.
    var notebookShowsFolders: Bool {
        didSet { if !AppModel.isDemo { UserDefaults.standard.set(notebookShowsFolders, forKey: "notebookShowsFolders") } }
    }
    /// A section being named in place. Here so that folding the phone keeps it.
    var namingSection: UUID?
    var sectionName = ""
    /// A section the notebook should open and go to.
    var notebookTarget: String?
    /// Whether summaries, answers and bias checks are kept in the notebook.
    var keepsAnswers: Bool {
        didSet { if !AppModel.isDemo { UserDefaults.standard.set(!keepsAnswers, forKey: "dropsAnswers") } }
    }
    /// What is half written in the notebook, by page, so it can't end up on another one.
    /// Private tabs have their own, dropped when the tab closes.
    private var drafts: [String: String] = [:]
    var composerText: String {
        get { Notebook.key(for: tabs.selected).flatMap { drafts[$0] } ?? "" }
        set {
            guard let key = Notebook.key(for: tabs.selected) else { return }
            drafts[key] = newValue.isEmpty ? nil : newValue
        }
    }

    /// Puts a question back into the box of the page it was asked on.
    func restoreDraft(_ text: String, key: String) {
        if drafts[key] == nil { drafts[key] = text }
    }

    /// Whether the notebook opens beside the page when the phone opens. Follows the person's last choice.
    @ObservationIgnored private var keepsNotebookOpen = true
    var noteColor: HighlightColor = .yellow
    private(set) var draftIsPrivate = false
    var screen: AppScreen?

    /// The address bar's text lives here so that folding the phone mid-search keeps it.
    private(set) var isEditingAddress = false
    /// Goes up whenever the field should take the keyboard, also when editing is already under way.
    private(set) var addressFocusRequests = 0
    var addressText = ""
    var addressEdited = false
    var showsSearchSuggestions: Bool {
        didSet {
            if !AppModel.isDemo { UserDefaults.standard.set(!showsSearchSuggestions, forKey: "hidesSearchSuggestions") }
        }
    }

    /// The note whose highlight was tapped on the page.
    var focusedNoteID: UUID?
    /// Where an upright fold cuts the window while the phone is partly folded. Nil when flat or closed.
    var activeFold: ClosedRange<CGFloat>?
    /// Set by the root view from the horizontal size class.
    var isCompactLayout = true
    var searchEngine: SearchEngine {
        didSet {
            if !AppModel.isDemo { UserDefaults.standard.set(searchEngine.rawValue, forKey: "searchEngine") }
        }
    }

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let sessionURL: URL?
    private let sessionNotice: String?

    private init() {
        let demo = AppModel.isDemo
        let folder = demo ? nil : AppModel.makeFolder()
        let notes = NoteStore(fileURL: folder?.appendingPathComponent("notes.json"))
        let features = FeatureStore(fileURL: folder?.appendingPathComponent("features.json"))
        let library = LibraryStore(fileURL: folder?.appendingPathComponent("library.json"))
        var sessionURL = folder?.appendingPathComponent("session.json")
        let context = BrowserContext(notes: notes, features: features, library: library)

        var session: TabSession?
        var sessionNotice: String?
        if let file = sessionURL {
            let loaded = TabSession.load(from: file)
            session = loaded.session
            sessionNotice = loaded.notice
            if !loaded.writable { sessionURL = nil }
        }

        self.notes = notes
        self.features = features
        self.library = library
        self.sessionURL = sessionURL
        self.sessionNotice = sessionNotice
        self.tabs = TabStore(context: context, session: session)
        self.assistant = PageAssistant()
        let stored = demo ? nil : UserDefaults.standard.string(forKey: "searchEngine")
        self.shutFolders = demo ? [] : Set(UserDefaults.standard.stringArray(forKey: "shutFolders") ?? [])
        self.notebookShowsFolders = !demo && UserDefaults.standard.bool(forKey: "notebookShowsFolders")
        self.keepsAnswers = demo || !UserDefaults.standard.bool(forKey: "dropsAnswers")
        self.showsSearchSuggestions = demo || !UserDefaults.standard.bool(forKey: "hidesSearchSuggestions")
        self.searchEngine = stored.flatMap { SearchEngine(rawValue: $0) } ?? .google

        context.onSessionChange = { [weak self] in self?.scheduleSave() }
        context.onHighlightTapped = { [weak self] noteID in
            self?.focusedNoteID = noteID
            self?.panel = .notebook
        }
        context.onTabChange = { [weak self] in self?.tabChanged() }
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
        if let index = arguments.firstIndex(of: "-url"), index + 1 < arguments.count,
           let url = URL(string: arguments[index + 1]) {
            tabs.selected.load(url)
            return
        }
        if name == "start" || name == "typing" || name == "personalize" {
            Demo.addSites(to: library)
            if name == "personalize" { screen = .personalize }
            if name == "typing" { beginAddressEditing() }
            return
        }
        if name == "allnotes" {
            Demo.addNotebook(to: notes)
            screen = .allNotes
        }
        if name == "sections" { Demo.addNotebook(to: notes) }
        if name == "blocked" {
            features.blockHost(Demo.blockedURL.host ?? "")
            tabs.selected.load(Demo.blockedURL)
            return
        }
        tabs.selected.load(Demo.sampleURL)
        switch name {
        case "notes", "sections": panel = .notebook
        case "assistant":
            panel = .notebook
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                Notebook(tab: self.tabs.selected).summarize(.brief)
            }
        case "focus":
            // No countdown here, so a switch changes as soon as it is tapped.
            features.delaysLoosening = false
            panel = .focus
        case "delay": panel = .focus
        case "shorts":
            // Blocked before anything is fetched.
            features.delaysLoosening = false
            tabs.selected.load(URL(string: "https://m.youtube.com/shorts/")!)
            panel = .focus
        case "library":
            Demo.addSites(to: library)
            panel = .library
        case "tabs":
            Demo.addSites(to: library)
            tabs.newTab(url: nil, isPrivate: false, select: false)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                self?.show(.tabs)
            }
        default: break
        }
    }

    private func tabChanged() {
        isEditingAddress = false
        syncAddress()
        let open = Set(tabs.tabs.map { $0.id.uuidString })
        drafts = drafts.filter { entry in
            // Private keys start with the tab's id.
            guard UUID(uuidString: String(entry.key.prefix(36))) != nil else { return true }
            return open.contains(String(entry.key.prefix(36)))
        }
    }

    // MARK: Address bar

    /// What the field holds before anyone types: the address, or the words of a search.
    func syncAddress() {
        guard !isEditingAddress else { return }
        let url = tabs.selected.url
        addressText = url.map { SearchEngine.terms(in: $0) ?? $0.absoluteString } ?? ""
        addressEdited = false
    }

    func beginAddressEditing() {
        addressFocusRequests += 1
        guard !isEditingAddress else { return }
        syncAddress()
        if isCompactLayout { panel = nil }
        tabs.selected.barCollapsed = false
        isEditingAddress = true
    }

    func endAddressEditing() {
        guard isEditingAddress else { return }
        isEditingAddress = false
        syncAddress()
    }

    func commitAddress() {
        // Go on an untouched address means "this page again", never a fresh reading of its text.
        if !addressEdited && tabs.selected.url != nil {
            tabs.selected.reload()
            return endAddressEditing()
        }
        guard let url = AddressParser.destination(for: addressText, search: searchEngine) else { return endAddressEditing() }
        go(to: url)
    }

    /// Opens a page in the current tab, from the address bar or the start page.
    func go(to url: URL) {
        tabs.selected.load(url)
        endAddressEditing()
    }

    func newTab(isPrivate: Bool) {
        endAddressEditing()
        screen = nil
        tabs.newTab(url: nil, isPrivate: isPrivate, select: true)
    }

    func open(_ url: URL, inNewTab: Bool) {
        endAddressEditing()
        screen = nil
        if inNewTab {
            tabs.newTab(url: url, isPrivate: false, select: true)
        } else {
            tabs.selected.load(url)
        }
    }

    /// Shows a full screen. The panel closes first so only one sheet is ever up.
    func show(_ screen: AppScreen) {
        endAddressEditing()
        if isCompactLayout { panel = nil }
        if screen == .tabs { tabs.selected.updateSnapshot() }
        self.screen = screen
    }

    var isEditingNote: Bool { noteDraft != nil || editingNoteID != nil }

    func edit(_ note: Note) {
        noteDraft = nil
        noteText = note.text
        noteColor = note.color
        noteSection = note.sectionID
        editingNoteID = note.id
    }

    /// Opens the full editor on a new note, with anything already written.
    func writeNote(url: URL, title: String, section: UUID? = nil, text: String = "", isPrivate: Bool = false) {
        noteDraft = NoteDraft(anchor: nil, url: url, title: title, section: section)
        noteText = text
        draftIsPrivate = isPrivate
    }

    func delete(_ note: Note) {
        notes.delete(note.id)
        deletedNote = note
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if self?.deletedNote?.id == note.id { self?.deletedNote = nil }
        }
    }

    func undoDelete() {
        guard let note = deletedNote else { return }
        notes.restore(note)
        deletedNote = nil
    }

    /// Goes to a highlight, opening its page first when another one is showing.
    func showOnPage(_ note: Note) {
        let tab = tabs.selected
        focusedNoteID = note.id
        if tab.url.flatMap({ PageKey($0) }) == note.pageKey {
            screen = nil
            tab.scrollToHighlight(note.id)
        } else {
            open(note.pageURL, inNewTab: tab.url != nil)
            tabs.selected.pendingHighlight = note.id
        }
    }

    func showTag(_ tag: String) {
        notebookQuery = "#" + tag
        notebookPage = nil
        show(.allNotes)
    }

    func endNoteEditing() {
        noteDraft = nil
        editingNoteID = nil
        noteText = ""
    }

    /// Anything the person should know about saving and loading.
    var storeNotices: [String] {
        let all = [notes.loadNotice, notes.saveError, features.loadNotice, features.saveError,
                   library.loadNotice, library.saveError, sessionNotice]
        var seen: [String] = []
        for case let message? in all where !seen.contains(message) {
            seen.append(message)
        }
        return seen
    }

    func togglePanel(_ value: Panel) {
        endAddressEditing()
        if panel == value { closePanel() } else { panel = value }
        if value == .notebook && !isCompactLayout { keepsNotebookOpen = panel == .notebook }
    }

    /// Applies to every open tab on the same site.
    func stepZoom(_ direction: Int) {
        Look.shared.stepZoom(direction, for: tabs.selected.url)
        tabs.tabs.forEach { $0.applyZoom() }
    }

    /// The notebook with a summary on its way, ready for a question.
    func summarizePage() {
        endAddressEditing()
        let tab = tabs.selected
        guard tab.url != nil else { return }
        panel = .notebook
        if !isCompactLayout { keepsNotebookOpen = true }
        let state = assistant.panelState
        if let url = tab.url, let page = PageKey(url), notes.notes(for: page).contains(where: { $0.kind == .summary }) {
            notebookTarget = "summary"
            return
        }
        guard assistant.availability == .ready, let key = Notebook.key(for: tab), state.running?.key != key,
              state.pages[key]?.summaries.isEmpty ?? true else { return }
        Notebook(tab: tab).summarize(.brief)
    }

    func closePanel() {
        if panel == .notebook && !isCompactLayout { keepsNotebookOpen = false }
        panel = nil
    }

    /// Open, the notebook sits beside the page. Closed, the page comes first, unless something is being written.
    func layoutChanged(isCompact: Bool) {
        let folded = isCompact && !isCompactLayout
        isCompactLayout = isCompact
        if isCompact {
            if folded && panel == .notebook && composerText.isEmpty { panel = nil }
        } else if panel == nil && keepsNotebookOpen {
            panel = .notebook
        }
    }

    /// Something chosen from the menu over selected text.
    func handleSelection(_ action: SelectionAction, in tab: BrowserTab) async {
        guard let url = tab.url, let anchor = await tab.selectionAnchor(), tab.url == url else { return }
        switch action {
        case .highlight where !tab.isPrivate:
            notes.add(text: "", url: url, title: tab.title, anchor: anchor, color: .yellow)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .highlight, .note:
            // The editor warns before keeping anything from a private tab.
            noteDraft = NoteDraft(anchor: anchor, url: url, title: tab.title)
        case .explain:
            panel = .notebook
            Notebook(tab: tab).ask("Explain this passage in plain words: “\(anchor.exact.prefix(400))”")
        }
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
