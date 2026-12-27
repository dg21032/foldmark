import Foundation
import FoldCore

enum AssistantAvailability: Equatable, Sendable {
    case ready
    case unavailable(String)
}

enum SummaryStyle: String, CaseIterable, Identifiable, Sendable {
    case brief, detailed, simple

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brief: return "Brief"
        case .detailed: return "Detailed"
        case .simple: return "Plain words"
        }
    }
}

struct Exchange: Identifiable, Hashable, Sendable {
    let id: UUID
    var question: String
    var answer: String

    init(question: String, answer: String) {
        self.id = UUID()
        self.question = question
        self.answer = answer
    }
}

/// A passage worth keeping. The quote has been found in the page's own text.
struct KeyPoint: Hashable, Sendable {
    var quote: String
    var note: String
}

/// How a page words things. Every quote in it has been found in the page's own text.
struct BiasReport: Hashable, Sendable {
    struct Example: Identifiable, Hashable, Sendable {
        var quote: String
        var technique: String
        var why: String
        var id: String { quote }
    }

    var kind: String
    var mainClaim: String
    var examples: [Example]
    var sourcing: String
    var missingPerspectives: [String]
    var limits: String
    /// The model offered quotes but none could be found in the page.
    var unconfirmed: Bool = false

    static let noExamples = "No loaded wording was found."
    static let unconfirmedExamples = "The examples couldn't be confirmed against the page, so they were left out."

    var emptyNote: String {
        unconfirmed ? BiasReport.unconfirmedExamples : BiasReport.noExamples
    }

    var plainText: String {
        var lines = ["Kind of piece: " + kind, "Main claim: " + mainClaim]
        if examples.isEmpty {
            lines.append(emptyNote)
        } else {
            lines.append("Wording to notice:")
            for example in examples {
                lines.append("• \"\(example.quote)\" (\(example.technique)): \(example.why)")
            }
        }
        lines.append("Sourcing: " + sourcing)
        if !missingPerspectives.isEmpty {
            lines.append("Views not represented: " + missingPerspectives.joined(separator: "; "))
        }
        lines.append(limits)
        return lines.joined(separator: "\n")
    }
}

enum AssistantError: LocalizedError {
    case unavailable(String)
    case noText
    case noPage
    case unsupportedLanguage
    case badResponse
    case replaced
    case stillLoading
    case tooShort
    case noKeyPoints

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): return message
        case .noText: return "There's no readable text on this page yet."
        case .noPage: return "The page changed or hasn't finished loading. Try again."
        case .unsupportedLanguage: return "Apple Intelligence doesn't support this language yet."
        case .badResponse: return "That didn't come out right. Try again."
        case .replaced: return "This was stopped because another request started. Try again."
        case .stillLoading: return "The page hasn't finished loading."
        case .tooShort: return "There isn't enough text on this page to work with."
        case .noKeyPoints: return "No passages could be matched to the page's text. Try again."
        }
    }
}
