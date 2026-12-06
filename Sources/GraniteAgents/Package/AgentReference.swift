//  WHAT: A table an agent carries in its code, as data: rows found by a key (a name, an address), each with the part of an
//        answer a knowing action gives for that key. Its name says where a call's key is read: the person's ask, or input
//        fields.
//  PIN:  DATA, NOT A HINT (2026-12-06). A row is the agent's own table row, encoded (`Row(_:answers:_:)`): what a host
//        shows a model is the table's keys and the fields its rows set, never a sentence about them.
//  PIN:  A ROW IS HELD TO `output`. Each row's `answers` is read against the output's schema in part (no field demanded,
//        no field the schema does not name), and every action that knows the table gives its top keys
//        (`AgentActionCheck`). A row is a fact a call stands on, not a promise each answer is checked against: a call's
//        own fields win over the ask.

import Foundation

/// A table an agent carries as data: rows found by a key, each with the part of an answer it gives.
public struct AgentReference: Codable, Sendable, Equatable {
    /// One row: its key, and the part of an answer a knowing action gives for it.
    public struct Row: Codable, Sendable, Equatable {
        /// What a row is found by: `harbor`, `example.com`.
        public var key: String
        /// The part of an answer a knowing action gives for this key: `{"deck": {"font": "serif"}}`; empty: it sets none.
        public var answers: [String: AgentJSON]

        public init(_ key: String, answers: [String: AgentJSON] = [:]) { self.key = key; self.answers = answers }

        /// `value` encoded under `answerKey`, its nulls left out: the agent's own table row as its answer writes it.
        /// A value that does not encode answers nothing (`[:]`), which the declaration check names.
        public init<T: Encodable>(_ key: String, answers answerKey: String, _ value: T) {
            self.key = key
            guard let data = try? JSONEncoder().encode(value), let read = AgentJSON(data: data) else {
                answers = [:]
                return
            }
            answers = [answerKey: Self.unnulled(read)]
        }

        /// `value` with every null an object holds left out, at every depth.
        private static func unnulled(_ value: AgentJSON) -> AgentJSON {
            switch value {
            case .object(let object): return .object(object.filter { $0.value != .null }.mapValues(unnulled))
            case .array(let items): return .array(items.map(unnulled))
            default: return value
            }
        }
    }

    /// The word `from` uses for the person's ask (`AgentHost.ask`). It always means the ask, never an input field.
    public static let ask = "ask"

    /// The table's name, one lowercase word: `themes`, `pages`.
    public var name: String
    /// What a row is found by, one lowercase word: `name`, `address`.
    public var by: String
    /// Where a call's key is read, in reading order: `ask` and/or input field names; at least one.
    public var from: [String]
    /// The table's rows, in the agent's order.
    public var rows: [Row]

    public init(name: String, by: String, from: [String], rows: [Row]) {
        self.name = name; self.by = by; self.from = from; self.rows = rows
    }
}
