import Foundation
import FoundationModels

enum Action: String, CaseIterable {
    case openFile = "open_file", openApp = "open_app", summarize, fixGrammar = "fix_grammar", changeTone = "change_tone", todos = "list_todos", unsupported
}

struct Route { var action: Action; var target: String }

/// Asks the on-device model which action a command means. It never touches files itself.
enum Router {
    // Plain-text output on purpose: with structured output, Apple's safety filter
    // blocks harmless Taglish such as "paki-summarize nito".
    static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

    static let instructions = """
    You turn a user's command into one action for a Mac assistant. Commands may be English, Tagalog or Taglish.
    open_file: open or find a document, deck, sheet, PDF or other file. target = the words describing the file, including any time words.
    open_app: open an application. target = the app name.
    summarize: summarize the attached file or copied text.
    fix_grammar: correct grammar or spelling of the copied text.
    change_tone: rewrite the given text in another tone or length, such as polite, formal, casual or shorter.
    list_todos: list the tasks, to-dos or action items in the given text.
    unsupported: anything else, such as deleting, sending messages, or general questions.
    Reply with exactly one line: action | target. Leave target blank unless the action is open_file or open_app.
    Keep time words such as yesterday, kahapon or last week in target.
    Examples:
    "show me my onboarding notes" -> open_file | onboarding notes
    "open the slides I edited last week" -> open_file | slides edited last week
    "paki-open ng Zoom" -> open_app | Zoom
    "ano laman nito, pakiiklian" -> summarize |
    "mali ata grammar ko, pakitama" -> fix_grammar |
    "make it sound nicer" -> change_tone |
    "gawin mong mas formal" -> change_tone |
    "what do I need to do here" -> list_todos |
    "ano mga gagawin ko dito" -> list_todos |
    "i-delete mo yan" -> unsupported |
    "what is the weather today" -> unsupported |
    "sing me a song" -> unsupported |
    "message this to Leo" -> unsupported |
    """

    static func route(_ command: String) async throws -> Route {
        let session = LanguageModelSession(model: model, instructions: instructions)
        let reply = try await session.respond(to: "Command: \(command)", options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 60))   // one short line; without a cap it can ramble
        return parse(reply.content)
    }

    /// The model sometimes writes "Action: open_file | x" or "action | target: open_file | x".
    static func parse(_ reply: String) -> Route {
        let line = reply.lowercased()
        let action = Action.allCases
            .compactMap { a in line.range(of: a.rawValue).map { ($0.lowerBound, a) } }
            .min { $0.0 < $1.0 }?.1 ?? .unsupported
        let target = line.contains("|") ? line.split(separator: "|", omittingEmptySubsequences: false).last! : ""
        return Route(action: action, target: target.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
