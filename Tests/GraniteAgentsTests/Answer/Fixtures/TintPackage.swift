import Foundation
import GraniteAgents

/// A made-up picture agent of one action and no `action` field: every call tints, writes the picture into the host's
/// folder and answers its size, without saying `action`.
struct TintPackage: GraniteAgentPackage {
    struct Input: Codable, Sendable {
        var name: String?
        var directory: String?
    }

    struct Answer: AgentAnswer, Equatable {
        var paths: [String]
        var made: [AgentMade]
        var width: Int
        var height: Int
    }

    typealias Event = Answer
    typealias Output = Answer
    typealias Compute = Void

    static let word = "tint"
    static let summary = "tints a picture."
    static let makes = [AgentMake(kind: "image", what: "a tinted picture", into: ["*"])]
    static let actions: [AgentAction] = [.acts("tint", gives: ["width", "height"], makes: ["image"])]

    func run(_ input: Input, context: Context) -> AsyncThrowingStream<Answer, Error> {
        AsyncThrowingStream { continuation in
            do {
                let folder = URL(fileURLWithPath: context.host.directory ?? input.directory ?? FileManager.default.currentDirectoryPath)
                let file = folder.appendingPathComponent("\(input.name ?? "tinted").png")
                try Data([0]).write(to: file)
                continuation.yield(Answer(paths: [file.path], made: [AgentMade(kind: "image", name: input.name ?? "tinted", path: file.path)],
                                          width: 4, height: 3))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }
}
