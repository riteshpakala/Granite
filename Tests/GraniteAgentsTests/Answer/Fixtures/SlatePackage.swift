import Foundation
import GraniteAgents

/// A made-up deck agent that declares its actions and a table of themes: it outlines (looks), makes a deck (acts),
/// exports one (acts, requires `path`) and checks one (looks, only as the default in test). It answers well, or breaks
/// its answer in the way `mode` names; an acting call in a quiet phase it refuses itself, as `call`.
struct SlatePackage: GraniteAgentPackage {
    enum Action: String, Codable, Sendable, CaseIterable { case outline, deck, export }
    enum Theme: String, Codable, Sendable, CaseIterable {
        case harbor, ledger

        /// What a deck in this theme looks like: the agent's own table row.
        var look: Look {
            switch self {
            case .harbor: return Look(font: .serif, palette: "tide")
            case .ledger: return Look(font: .sans, palette: "ink")
            }
        }
    }
    enum Font: String, Codable, Sendable, CaseIterable { case serif, sans }

    struct Look: Codable, Sendable, Equatable {
        var font: Font
        var palette: String
    }

    struct Deck: Codable, Sendable, Equatable {
        var font: Font
        var palette: String
        var slides: Int
        var aspect: Double
        var title: String?
    }

    struct Input: Codable, Sendable {
        var action: Action?
        var theme: Theme?
        var path: String?
        /// `astray` answers `deck`, writing nothing, whatever was chosen; `unsaid` leaves `action` out; `extra` adds a
        /// key the action does not give; `short` leaves out the key it gives.
        var mode: String?
        var directory: String?
    }

    struct Answer: AgentAnswer, Equatable {
        var action: String?
        var paths: [String]
        var made: [AgentMade] = []
        var outline: [String]?
        var deck: Deck?
        var pages: Int?
        var verdict: String?
    }

    typealias Event = Answer
    typealias Output = Answer
    typealias Compute = Void

    static let word = "slate"
    static let summary = "outlines, makes and exports slide decks."
    static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
    static let makes = [AgentMake(kind: "deck", what: "a slide deck", into: ["decks/*"]),
                        AgentMake(kind: "pdf", what: "a deck exported to print", into: ["exports/*"])]
    static let themes = AgentReference(name: "themes", by: "name", from: [AgentReference.ask, "theme"],
                                       rows: Theme.allCases.map { AgentReference.Row($0.rawValue, answers: "deck", $0.look) })
    static let references = [themes]
    static let actions: [AgentAction] = [
        .looks("outline", gives: ["outline"], defaultIn: [.sourcing, .strategizing]),
        .acts("deck", knows: ["themes"], gives: ["deck"], makes: ["deck"], defaultIn: [.craft]),
        .acts("export", reads: ["path"], required: ["path"], gives: ["pages"], makes: ["pdf"]),
        .looks("check", gives: ["verdict"], defaultIn: [.test]),
    ]

    /// Whether a run began: a call refused before it runs leaves it false.
    nonisolated(unsafe) static var ran = false

    func run(_ input: Input, context: Context) -> AsyncThrowingStream<Answer, Error> {
        Self.ran = true
        return AsyncThrowingStream { continuation in
            do {
                let phase = context.host.phase
                let chosen = input.action?.rawValue ?? Self.chosen(in: phase)
                if let phase, !phase.changes, ["deck", "export"].contains(chosen) {
                    throw AgentRefusal(.call, "`\(chosen)` makes things, and a call in `\(phase.rawValue)` changes nothing: call it in craft")
                }
                let folder = URL(fileURLWithPath: context.host.directory ?? input.directory ?? FileManager.default.currentDirectoryPath)
                var answer: Answer
                switch input.mode == "astray" ? "deck" : chosen {
                case "deck":
                    let theme = input.theme ?? (context.host.ask?.contains("ledger") == true ? .ledger : .harbor)
                    answer = Answer(action: "deck", paths: [], deck: Deck(font: theme.look.font, palette: theme.look.palette, slides: 10, aspect: 1.5))
                    if input.mode != "astray" {
                        let file = folder.appendingPathComponent("decks/talk.deck.json")
                        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try Data("{}".utf8).write(to: file)
                        answer.paths = [file.path]
                        answer.made = [AgentMade(kind: "deck", name: "talk", path: file.path)]
                    }
                case "export":
                    let file = folder.appendingPathComponent(input.path ?? "exports/talk.pdf")
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data("%PDF".utf8).write(to: file)
                    answer = Answer(action: "export", paths: [file.path], made: [AgentMade(kind: "pdf", name: "talk", path: file.path)], pages: 12)
                case "check":
                    answer = Answer(action: "check", paths: [], verdict: "reads well")
                default:
                    answer = Answer(action: "outline", paths: [], outline: ["opening", "the case", "close"])
                }
                switch input.mode {
                case "unsaid": answer.action = nil
                case "extra": answer.verdict = "reads well"
                case "short": answer.outline = nil; answer.deck = nil; answer.pages = nil; answer.verdict = nil
                default: break
                }
                continuation.yield(answer)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    /// What a call that names no action does in `phase`: what each action's `defaultIn` says.
    static func chosen(in phase: AgentPhase?) -> String {
        guard let phase else { return "outline" }
        return actions.first { $0.defaultIn.contains(phase) }?.name ?? "outline"
    }
}
