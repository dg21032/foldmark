import AppIntents
import Foundation
import FoldCore

struct SiriError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// Resumes a continuation once, whichever of the work and the deadline gets there first.
@MainActor
private final class FirstResult<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, Error>?

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func finish(_ result: Result<Value, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

@MainActor
private enum SiriPage {
    /// One limit for the whole intent, page and model together. Siri gives up soon after.
    static func withDeadline<Value: Sendable>(
        _ work: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, Error>) in
            let first = FirstResult(continuation)
            let task = Task { @MainActor in
                do {
                    first.finish(.success(try await work()))
                } catch {
                    first.finish(.failure(error))
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                // Answer first: the model may be slow to notice it was cancelled.
                first.finish(.failure(SiriError(message: "That took too long. Try it in Foldmark.")))
                task.cancel()
            }
        }
    }

    /// The given page, or the selected tab. Never a private or blocked one.
    static func tab(_ page: WebPageEntity?) throws -> BrowserTab {
        let tabs = AppModel.shared.tabs
        if let page {
            let match = tabs.tabs.first { WebPageEntity.exposable($0) && $0.url?.absoluteString == page.id }
            if let match { return match }
            throw SiriError(message: "That page isn't open in Foldmark.")
        }
        let tab = tabs.selected
        if tab.isPrivate { throw SiriError(message: "Private tabs aren't available to Siri.") }
        if !WebPageEntity.exposable(tab) { throw SiriError(message: "There's no page open in Foldmark.") }
        return tab
    }

    static func article(_ page: WebPageEntity?) async throws -> Article {
        let tab = try SiriPage.tab(page)
        do {
            // Siri gives up on an intent that takes long, so don't wait long for the page.
            return try await PageAssistant.readPage(tab, timeout: .seconds(12))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SiriError(message: PageAssistant.message(for: error))
        }
    }

    static func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> String {
        var text = ""
        do {
            for try await partial in stream { text = partial }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SiriError(message: PageAssistant.message(for: error))
        }
        try Task.checkCancellation()
        return text
    }

    /// A spoken version of up to two short sentences. The full text goes in the result's value.
    static func short(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "• ", with: "")
            .replacingOccurrences(of: "- ", with: "")
            .replacingOccurrences(of: "\n", with: " ")
        var sentences: [String] = []
        flat.enumerateSubstrings(in: flat.startIndex..<flat.endIndex, options: .bySentences) { part, _, _, stop in
            if let part { sentences.append(part.trimmingCharacters(in: .whitespaces)) }
            if sentences.count == 2 { stop = true }
        }
        let joined = sentences.joined(separator: " ")
        return joined.count > 240 ? String(joined.prefix(237)) + "…" : joined
    }

    static func paidNote(_ article: Article) -> String {
        article.access == .paid ? "\n\nOnly the visible text of this subscriber page was used." : ""
    }
}

struct SummarizePageIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Summarize page"
    static var description = IntentDescription("Summarizes a page open in Foldmark, on this device.")

    @Parameter(title: "Page")
    var page: WebPageEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let target = page
        let (article, text) = try await SiriPage.withDeadline { () -> (Article, String) in
            let article = try await SiriPage.article(target)
            let stream = AppModel.shared.assistant.summary(of: article, style: .brief, bounded: true)
            return (article, try await SiriPage.collect(stream))
        }
        return .result(value: text + SiriPage.paidNote(article),
                       dialog: IntentDialog(stringLiteral: SiriPage.short(text)))
    }
}

struct AskPageIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Ask about page"
    static var description = IntentDescription("Answers a question from a page open in Foldmark.")

    @Parameter(title: "Question")
    var question: String

    @Parameter(title: "Page")
    var page: WebPageEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let target = page
        let asked = question
        let (article, text) = try await SiriPage.withDeadline { () -> (Article, String) in
            let article = try await SiriPage.article(target)
            let stream = AppModel.shared.assistant.answer(asked, about: article, history: [])
            return (article, try await SiriPage.collect(stream))
        }
        return .result(value: text + SiriPage.paidNote(article),
                       dialog: IntentDialog(stringLiteral: SiriPage.short(text)))
    }
}

struct CheckFramingIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Check for bias"
    static var description = IntentDescription("Points out loaded wording and sourcing on a page.")

    @Parameter(title: "Page")
    var page: WebPageEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let target = page
        let (article, report) = try await SiriPage.withDeadline { () -> (Article, BiasReport) in
            let article = try await SiriPage.article(target)
            do {
                let report = try await AppModel.shared.assistant.biasReport(for: article, bounded: true)
                return (article, report)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SiriError(message: PageAssistant.message(for: error))
            }
        }
        let count = report.examples.count
        let spoken = count == 0
            ? report.emptyNote
            : "Found \(count) wording \(count == 1 ? "example" : "examples") to notice. The details are in the result."
        return .result(value: report.plainText + SiriPage.paidNote(article),
                       dialog: IntentDialog(stringLiteral: spoken))
    }
}

struct AddNoteIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Add note to page"
    static var description = IntentDescription("Saves a note on a page open in Foldmark.")

    @Parameter(title: "Note")
    var text: String

    @Parameter(title: "Page")
    var page: WebPageEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<NoteEntity> & ProvidesDialog {
        let tab = try SiriPage.tab(page)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = tab.url,
              let note = AppModel.shared.notes.add(text: trimmed, url: url, title: tab.title, anchor: nil, color: .yellow)
        else { throw SiriError(message: "Couldn't save that note.") }
        tab.refreshHighlights()
        return .result(value: NoteEntity(note: note), dialog: IntentDialog("Note saved."))
    }
}

struct FindNotesIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Find notes"
    static var description = IntentDescription("Searches your Foldmark notes.")

    @Parameter(title: "Search")
    var query: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[NoteEntity]> & ProvidesDialog {
        let all = AppModel.shared.notes.search(query)
        let found = all.prefix(20).map { NoteEntity(note: $0) }
        let spoken: String
        if let first = found.first {
            spoken = "Found \(all.count) \(all.count == 1 ? "note" : "notes"). First: \(first.text.prefix(120))"
        } else {
            spoken = "No notes match."
        }
        return .result(value: Array(found), dialog: IntentDialog(stringLiteral: spoken))
    }
}

struct OpenPageIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Open page"
    static var description = IntentDescription("Opens a web address in Foldmark.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Address")
    var url: URL

    @MainActor
    func perform() async throws -> some IntentResult {
        let scheme = url.scheme?.lowercased()
        guard scheme == "http" || scheme == "https" else {
            throw SiriError(message: "Foldmark only opens web addresses.")
        }
        AppModel.shared.open(url, inNewTab: true)
        return .result()
    }
}

/// Only ever tightens. Lifting a ban or unblocking a site has to be done in the app.
struct SetFeatureBanIntent: AppIntent {
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var title: LocalizedStringResource = "Ban feature or block site"
    static var description = IntentDescription("Turns on a feature ban or blocks a site. Undo it in the app.")

    @Parameter(title: "Feature or site")
    var target: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppModel.shared.features
        let wanted = target.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if wanted.isEmpty { throw SiriError(message: "Say which feature or site.") }

        var matches: [(id: String, name: String)] = []
        for feature in store.catalog.global {
            if feature.id.lowercased() == wanted || feature.name.lowercased() == wanted {
                matches.append((id: feature.id, name: feature.name))
            }
        }
        for site in store.catalog.sites {
            for feature in site.features {
                let short = feature.name.lowercased()
                let full = site.name.lowercased() + " " + short
                if feature.id.lowercased() == wanted || short == wanted || full == wanted {
                    matches.append((id: feature.id, name: site.name + " " + feature.name))
                }
            }
        }
        if matches.count > 1 {
            throw SiriError(message: "Several features are called that. Include the site name.")
        }
        if let match = matches.first {
            store.setBanned(true, featureID: match.id)
            reapply()
            return .result(dialog: IntentDialog(stringLiteral: "\(match.name) is now banned."))
        }

        var host = wanted
        if let url = URL(string: wanted), let found = url.host { host = found }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        let looksLikeHost = parts.count >= 2 && parts.allSatisfy { !$0.isEmpty }
            && host.unicodeScalars.allSatisfy { allowed.contains($0) }
        if !looksLikeHost {
            throw SiriError(message: "I don't know that feature. For a site, say its address, like example.com.")
        }
        store.blockHost(host)
        reapply()
        return .result(dialog: IntentDialog(stringLiteral: "\(host) is now blocked."))
    }

    @MainActor
    private func reapply() {
        for tab in AppModel.shared.tabs.tabs {
            tab.applyFeatureRules()
        }
    }
}
