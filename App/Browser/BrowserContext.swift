import FoldCore
import Foundation

/// What a tab needs from the app. Tabs never reach for `AppModel.shared`, which is still being built when they start.
@MainActor
final class BrowserContext {
    let notes: NoteStore
    let features: FeatureStore
    let library: LibraryStore
    let blocker = ContentBlocker()
    /// Another tab came to the front.
    var onTabChange: @MainActor () -> Void = {}
    var onSessionChange: @MainActor () -> Void = {}
    var onHighlightTapped: @MainActor (UUID) -> Void = { _ in }

    init(notes: NoteStore, features: FeatureStore, library: LibraryStore) {
        self.notes = notes
        self.features = features
        self.library = library
    }
}
