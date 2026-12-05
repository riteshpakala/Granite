//  WHAT: Something that must be true of the machine for an agent's call to work, as the agent says it
//        (`GraniteAgentPackage.requires`): `internet` is the first. A host offers the agent only while each
//        requirement it knows holds, and says why when one does not.
//  PIN:  AN OPEN WORD, NOT A CLOSED LIST. A requirement is one lowercase word, and a host ignores one it does not
//        know: an agent may say a requirement before hosts check it, and an older host still offers the agent.

import Foundation

public struct AgentRequirement: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The machine can reach the internet.
    public static let internet = AgentRequirement(rawValue: "internet")

    /// What a host tells a model and a person the agent needs: "the internet".
    public var said: String {
        switch self {
        case .internet: return "the internet"
        default: return rawValue
        }
    }
}
