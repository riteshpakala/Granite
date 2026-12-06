import Foundation
import GraniteAgents

/// A package agent the runner fixture carries, to exercise every message of the wire: it says its text back,
/// notes as it goes, asks the host's model when told, calls the agent it needs when told, says the phase its call was
/// made in and a variable of its environment when asked, says the secrets its host handed it (and, told to, the value,
/// which comes back withheld), waits when told, and crashes when told.
struct ParrotPackage: GraniteAgentPackage {
    struct Input: Codable, Sendable {
        var text: String
        var notes: Int?
        var askModel: Bool?
        var delay: Double?
        var crash: Bool?
        var fail: Bool?
        var fault: Bool?
        var callAgent: Bool?
        var env: String?
        var echoSecret: Bool?
        var directory: String?
    }

    struct Said: Codable, Sendable, Equatable {
        var said: String
        var modelSaid: Int?
        var directory: String?
        var hostDirectory: String?
        var ask: String?
        var attachments: [String]?
        var support: String?
        var agentSaid: String?
        var phase: String?
        var envSaid: String?
        var secrets: [String]?
        var secretLength: Int?
        var secretSaid: String?
        var pid: Int32
    }

    struct Count: Decodable { let n: Int }
    /// A refusal of the call, as an agent's own error says one.
    struct Failure: Error, CustomStringConvertible, AgentRefusing {
        var description: String { "told to fail" }
        var refusal: AgentRefusal { AgentRefusal(.call, "told to fail: leave out `fail`") }
    }
    /// The agent's own fault: no refusal.
    struct Broke: Error, CustomStringConvertible { var description: String { "it broke" } }

    typealias Event = Said
    typealias Output = Said
    typealias Compute = Void

    static let word = "parrot"
    static let summary = "says its text back, in a process of its own."
    static let fields = ["text": "what to say"]
    static let guide = "Give it text; it says it back."
    static let takes = ["public.image"]
    static let keeps: String? = "the lines it has said"
    static let needs = [AgentNeed(word: "echo", why: "says the text back")]
    static let phases: [AgentPhase] = [.sourcing, .craft, .test]
    static let requires: [AgentRequirement] = [.internet]
    static let secrets = [AgentSecret(name: "PARROT_TOKEN", why: "says it was handed one", url: "https://example.com/tokens")]

    func run(_ input: Input, context: Context) -> AsyncThrowingStream<Said, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    print("this line must not reach the wire")
                    for index in 0..<(input.notes ?? 0) { context.host.note("note \(index + 1)") }
                    if input.crash == true { abort() }
                    if input.fail == true { throw Failure() }
                    if input.fault == true { throw Broke() }
                    if let delay = input.delay { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                    var said = Said(said: input.text, directory: input.directory, hostDirectory: context.host.directory,
                                    ask: context.host.ask, attachments: context.host.attachments.isEmpty ? nil : context.host.attachments,
                                    support: context.host.support, phase: context.host.phase?.rawValue,
                                    envSaid: input.env.flatMap { ProcessInfo.processInfo.environment[$0] },
                                    secrets: context.host.secrets.isEmpty ? nil : context.host.secrets,
                                    secretLength: context.host.secret("PARROT_TOKEN")?.count, pid: getpid())
                    if input.echoSecret == true { said.secretSaid = context.host.secret("PARROT_TOKEN") }
                    if input.askModel == true {
                        said.modelSaid = try await context.host.model(for: Self.word).object(Count.self, system: "Count.", user: "How many?",
                                                                                              maxTokens: 16, seconds: 5).n
                    }
                    if input.callAgent == true {
                        said.agentSaid = try await context.host.agents(for: Self.word, needing: "echo")
                            .call("echo", input: ["text": input.text], as: String.self)
                    }
                    continuation.yield(said)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

@used @section("__DATA_CONST,__granite")
let parrotRecord: GraniteRoster.Record = { GraniteRoster.record(ParrotPackage.self) }
