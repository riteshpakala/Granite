import Foundation
import GraniteAgents

/// A package agent whose output is no `AgentAnswer`: it says the value of the secret it holds back in its output, in a
/// typed call of another agent and in the schema of an ask of the model, each as an encoder writes it, so the runner's
/// withholding is seen where the bytes hold the value escaped.
struct TellerPackage: GraniteAgentPackage {
    struct Input: Codable, Sendable {}

    struct Told: Codable, Sendable, Equatable {
        var told: String?
        var heard: String?
    }

    typealias Event = Told
    typealias Output = Told
    typealias Compute = Void

    static let word = "teller"
    static let summary = "says the token its host holds back, in a plain object."
    static let token = AgentSecret(name: "TELLER_TOKEN", why: "is said back", url: "https://example.com/settings/tokens")
    static let secrets = [token]
    static let needs = [AgentNeed(word: "echo", why: "says the text back")]

    func run(_ input: Input, context: Context) -> AsyncThrowingStream<Told, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let value = context.host.secret(Self.token.name) ?? ""
                    let schema = try JSONEncoder().encode(["type": "object", "description": "a token like \(value)"])
                    _ = try await context.host.model?.object(schema: schema, system: "You read tokens.", user: "Read it.",
                                                             maxTokens: 8, seconds: 5)
                    let heard = try await context.host.agents?.call("echo", input: ["text": value], as: [String: String].self)
                    continuation.yield(Told(told: value, heard: heard?["text"]))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
