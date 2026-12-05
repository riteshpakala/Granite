import Foundation
import GraniteAgents

/// A package agent that lists every phase and requires the internet: it says back the phase its call was made in,
/// and writes a file where its input says (the host's folder, or its own), so the promise of a quiet phase can be
/// broken and kept.
struct LookerPackage: GraniteAgentPackage {
    struct Input: Codable, Sendable {
        /// `folder` writes into the host's folder; `support` into the agent's own; left out, it writes nothing.
        var write: String?
        var directory: String?
    }

    struct Answer: AgentAnswer, Equatable {
        var paths: [String]
        var phase: String?
    }

    typealias Event = Answer
    typealias Output = Answer
    typealias Compute = Void

    static let word = "looker"
    static let summary = "looks, and says the phase it was called in."
    static let keeps: String? = "what it has looked at"
    static let phases: [AgentPhase] = [.test, .sourcing, .strategizing, .craft, .sourcing]
    static let requires: [AgentRequirement] = [.internet]

    func run(_ input: Input, context: Context) -> AsyncThrowingStream<Answer, Error> {
        AsyncThrowingStream { continuation in
            do {
                var paths: [String] = []
                let place: String? = switch input.write {
                case "folder": context.host.directory
                case "support": context.host.support
                default: nil
                }
                if let place {
                    let folder = URL(fileURLWithPath: place, isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let file = folder.appendingPathComponent("looked.txt")
                    try Data("looked".utf8).write(to: file)
                    paths = [file.path]
                }
                continuation.yield(Answer(paths: paths, phase: context.host.phase?.rawValue))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }
}
