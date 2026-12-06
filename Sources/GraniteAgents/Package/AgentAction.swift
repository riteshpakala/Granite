//  WHAT: One thing a call may ask an agent to do, as the agent declares it: whether it changes anything, the input
//        fields it reads and requires, the tables it knows (`references`, by name), what it makes, the keys its answer
//        gives, and the phases in which a call that names no action does it.
//  PIN:  DECLARED FROM THE AGENT'S OWN CODE (2026-12-06). Build actions from the enum the run switches on and the tables
//        it already reads, never as a hand-written copy beside them: the runner holds every answer to its action, so a
//        declaration that drifts from the run is refused in the agent's own tests.
//  PIN:  `gives` IS ALWAYS, `mayGive` IS SOMETIMES. A key every answer of the action carries, never null, is given; one
//        that depends on the folder or the call is maybe. A key in neither is refused (the top level is closed).

import Foundation

/// One thing a call may ask an agent to do, with its effect, what it reads, knows, makes and gives.
public struct AgentAction: Codable, Sendable, Equatable {
    /// What a call names it by in its `action` field: one lowercase word, unique among its package's.
    public var name: String
    /// Whether a call for it changes anything.
    public var effect: AgentEffect
    /// The input fields it reads besides `action`; nil: every field.
    public var reads: [String]?
    /// The fields a call that names it must give, among those it reads.
    public var required: [String]
    /// The tables it knows, by name, among its package's `references`.
    public var knows: [String]
    /// The package's own answer keys every answer of it carries, never null.
    public var gives: [String]
    /// The package's own answer keys an answer of it may carry.
    public var mayGive: [String]
    /// The kinds, among its package's `makes`, its answer's `made` and `expected` may name; empty: it makes nothing.
    public var makes: [String]
    /// The phases in which a call that names no action does it, in the order of a host's work.
    public var defaultIn: [AgentPhase]

    public init(_ name: String, _ effect: AgentEffect, reads: [String]? = nil, required: [String] = [], knows: [String] = [],
                gives: [String] = [], mayGive: [String] = [], makes: [String] = [], defaultIn: [AgentPhase] = []) {
        self.name = name; self.effect = effect; self.reads = reads; self.required = required; self.knows = knows
        self.gives = gives; self.mayGive = mayGive; self.makes = makes; self.defaultIn = AgentPhase.ordered(defaultIn)
    }

    /// An action that changes nothing, and so makes nothing.
    public static func looks(_ name: String, reads: [String]? = nil, required: [String] = [], knows: [String] = [],
                             gives: [String] = [], mayGive: [String] = [], defaultIn: [AgentPhase] = []) -> AgentAction {
        AgentAction(name, .looks, reads: reads, required: required, knows: knows, gives: gives, mayGive: mayGive, defaultIn: defaultIn)
    }

    /// An action that may make and change things.
    public static func acts(_ name: String, reads: [String]? = nil, required: [String] = [], knows: [String] = [],
                            gives: [String] = [], mayGive: [String] = [], makes: [String] = [], defaultIn: [AgentPhase] = []) -> AgentAction {
        AgentAction(name, .acts, reads: reads, required: required, knows: knows, gives: gives, mayGive: mayGive, makes: makes,
                    defaultIn: defaultIn)
    }

    /// The phases among `package`'s in which a call may do it: all of them for one that looks, those that change for one
    /// that acts.
    public func available(among package: [AgentPhase]) -> [AgentPhase] {
        AgentPhase.ordered(package).filter { effect == .looks || $0.changes }
    }

    // Codable, written by hand.
    // - Keys, in this order: name, effect, reads, required, knows, gives, mayGive, makes, defaultIn.
    // - Encoding leaves out a nil `reads` and every empty list. An empty `reads` ([]) is written, because it means
    //   "reads no field", which differs from nil.
    // - Decoding reads a missing list as [] and a missing `reads` as nil.
    // - So an entry stays short and reads back exactly.
    private enum Keys: String, CodingKey { case name, effect, reads, required, knows, gives, mayGive, makes, defaultIn }

    public init(from decoder: Decoder) throws {
        let keyed = try decoder.container(keyedBy: Keys.self)
        name = try keyed.decode(String.self, forKey: .name)
        effect = try keyed.decode(AgentEffect.self, forKey: .effect)
        reads = try keyed.decodeIfPresent([String].self, forKey: .reads)
        required = try keyed.decodeIfPresent([String].self, forKey: .required) ?? []
        knows = try keyed.decodeIfPresent([String].self, forKey: .knows) ?? []
        gives = try keyed.decodeIfPresent([String].self, forKey: .gives) ?? []
        mayGive = try keyed.decodeIfPresent([String].self, forKey: .mayGive) ?? []
        makes = try keyed.decodeIfPresent([String].self, forKey: .makes) ?? []
        defaultIn = try keyed.decodeIfPresent([AgentPhase].self, forKey: .defaultIn) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var keyed = encoder.container(keyedBy: Keys.self)
        try keyed.encode(name, forKey: .name)
        try keyed.encode(effect, forKey: .effect)
        try keyed.encodeIfPresent(reads, forKey: .reads)
        for (list, key) in [(required, Keys.required), (knows, .knows), (gives, .gives), (mayGive, .mayGive), (makes, .makes)] where !list.isEmpty {
            try keyed.encode(list, forKey: key)
        }
        if !defaultIn.isEmpty { try keyed.encode(defaultIn, forKey: .defaultIn) }
    }
}
