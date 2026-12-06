//  WHAT: A secret a package may ask its host for, by name (`EXAMPLE_TOKEN`): what it is for, and where a person makes one.
//        A package lists the ones it may ask for (`GraniteAgentPackage.secrets`); a host keeps the values the person
//        enters and hands a call the ones it holds (`AgentHost.secret(_:)`), so the agent can sign a CLI in.
//  PIN:  DECLARED, THEN HANDED. A host shows the names a package declares, and hands a call those alone: a run never
//        reads a secret its package does not name. An answer that asks for one (`AgentInteraction.secret`) names a
//        declared one.
//  PIN:  A NAME, NEVER A VALUE. Nothing here holds a value: an entry, an answer and a record carry the name, and the
//        value rides only the host's offer (`AgentHostSecrets`).

import Foundation

/// A secret a package may ask its host for, by name, with what it is for and where a person makes one.
public struct AgentSecret: Codable, Sendable, Equatable, Hashable {
    /// Its name, as an environment variable is named: `EXAMPLE_TOKEN`.
    public var name: String
    /// What it is for, in a sentence a host may show a person ("signs the example CLI in").
    public var why: String
    /// Where a person makes one: a web page. Nil: the agent says nothing of where.
    public var url: String?

    public init(name: String, why: String, url: String? = nil) {
        self.name = name; self.why = why; self.url = url
    }

    /// How a host keeps a secret the person enters, as an answer asks (`AgentInteraction.keep`): one lowercase word.
    /// An open word: a host keeps one it does not know as `stored`.
    public struct Keep: RawRepresentable, Codable, Sendable, Hashable {
        public let rawValue: String

        public init(rawValue: String) { self.rawValue = rawValue }

        public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        /// Kept for the agent's later calls until the person removes it. What a host does when an answer says nothing.
        public static let stored = Keep(rawValue: "stored")
        /// Handed to the agent's next call alone, then forgotten.
        public static let once = Keep(rawValue: "once")
    }
}
