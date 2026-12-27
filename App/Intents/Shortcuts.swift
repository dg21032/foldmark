import AppIntents

struct FoldmarkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SummarizePageIntent(),
            phrases: [
                "Summarize this page with \(.applicationName)",
                "Summarize this in \(.applicationName)"
            ],
            shortTitle: "Summarize page",
            systemImageName: "text.alignleft")
        AppShortcut(
            intent: AskPageIntent(),
            phrases: [
                "Ask about this page in \(.applicationName)",
                "Ask \(.applicationName) about this page"
            ],
            shortTitle: "Ask about page",
            systemImageName: "questionmark.bubble")
        AppShortcut(
            intent: CheckFramingIntent(),
            phrases: [
                "Check the framing with \(.applicationName)",
                "Check this page's wording in \(.applicationName)"
            ],
            shortTitle: "Check framing",
            systemImageName: "text.magnifyingglass")
        AppShortcut(
            intent: AddNoteIntent(),
            phrases: [
                "Add a note in \(.applicationName)",
                "Note this page in \(.applicationName)"
            ],
            shortTitle: "Add note",
            systemImageName: "note.text.badge.plus")
        AppShortcut(
            intent: FindNotesIntent(),
            phrases: [
                "Find my notes in \(.applicationName)",
                "Search \(.applicationName) notes"
            ],
            shortTitle: "Find notes",
            systemImageName: "magnifyingglass")
        AppShortcut(
            intent: OpenPageIntent(),
            phrases: [
                "Open a page in \(.applicationName)"
            ],
            shortTitle: "Open page",
            systemImageName: "safari")
        AppShortcut(
            intent: SetFeatureBanIntent(),
            phrases: [
                "Block a site in \(.applicationName)",
                "Ban a feature in \(.applicationName)"
            ],
            shortTitle: "Ban or block",
            systemImageName: "nosign")
    }
}
