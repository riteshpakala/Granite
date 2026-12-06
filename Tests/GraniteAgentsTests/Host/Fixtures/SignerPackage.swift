import Foundation
import GraniteAgents

/// A package agent that declares one secret: it says which secrets its host handed it and how long the one it signs with
/// is, asks for it when it has none, starts a sign-in when told, and, told to, says the value back in every place an
/// answer, a note, an ask of the model, a call of another agent or a failure can, so the runner's withholding is seen.
struct SignerPackage: GraniteAgentPackage {
    struct Input: Codable, Sendable {
        /// `use` (left out), `echo`, `refuse`, `fault`, `signin`, `undeclared`.
        var mode: String?
        var directory: String?
    }

    struct Answer: AgentAnswer, Equatable {
        var paths: [String] = []
        var notes: [String] = []
        var interactions: [AgentInteraction] = []
        var names: [String]
        var length: Int?
        var echoed: String?
        var other: String?
        var modelSaid: String?
    }

    /// The agent's own fault, saying what it was handed.
    struct Broke: Error, CustomStringConvertible { let description: String }

    typealias Event = Answer
    typealias Output = Answer
    typealias Compute = Void

    static let word = "signer"
    static let summary = "signs an example CLI in with the token its host holds."
    static let token = AgentSecret(name: "SIGNER_TOKEN", why: "signs the example CLI in", url: "https://example.com/settings/tokens")
    static let secrets = [token]
    static let needs = [AgentNeed(word: "echo", why: "says the text back")]

    func run(_ input: Input, context: Context) -> AsyncThrowingStream<Answer, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let value = context.host.secret(Self.token.name)
                    var answer = Answer(names: context.host.secrets, length: value?.count, other: context.host.secret("OTHER_TOKEN"))
                    switch input.mode ?? "use" {
                    case "echo":
                        let value = value ?? ""
                        context.host.note("signing in with \(value)")
                        answer.echoed = value
                        answer.notes = ["signed in with \(value)"]
                        answer.modelSaid = try await context.host.model?.text(system: "You sign in.", user: "the token is \(value)",
                                                                              maxTokens: 8, seconds: 5)
                        _ = try await context.host.agents?.call("echo", input: Data(#"{"text": "\#(value)"}"#.utf8))
                    case "refuse": throw AgentRefusal(.call, "the token \(value ?? "") was refused: make a new one")
                    case "fault": throw Broke(description: "the CLI said: bad token \(value ?? "")")
                    case "signin":
                        answer.interactions = [.signin(url: "https://example.com/device", code: "WDJB-MJHT", title: "Sign in to Example")]
                    case "undeclared": answer.interactions = [.secret(AgentSecret(name: "OTHER_TOKEN", why: "another"))]
                    default:
                        if value == nil { answer.interactions = [.secret(Self.token)] }
                    }
                    continuation.yield(answer)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
