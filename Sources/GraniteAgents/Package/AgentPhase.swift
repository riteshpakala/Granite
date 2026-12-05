//  WHAT: A phase of a host's work, as an agent names the ones it is available in: `sourcing` (the host gathers what
//        an answer or a plan will stand on), `strategizing` (it decides what to do: a plan is being written), `craft`
//        (it does the work) and `test` (it checks the work, and puts right what the checks found). A package lists the
//        phases in which a host's model may call it on its own choice (`GraniteAgentPackage.phases`), and a run reads
//        the phase its call was made in from its host (`AgentHost.phase`).
//  PIN:  THE AGENT'S OWN STATEMENT. The list is the agent saying where it belongs, in words a host shows its model
//        ("available in sourcing, strategizing, craft, test"): the model filters by it and the host holds a call
//        outside it. A host may still call an agent anywhere on a person's word, so Granite refuses no call for its
//        phase.
//  PIN:  SOURCING AND STRATEGIZING CHANGE NOTHING. An agent that lists either says a call made there changes nothing:
//        no file in the host's folder, nothing outside the machine. The answer check holds it to the files
//        (`AgentAnswerCheck`); the rest is its promise, as what it `makes` is.

import Foundation

public enum AgentPhase: String, Codable, Sendable, CaseIterable, Hashable {
    /// The host gathers what an answer or a plan will stand on. A call made here changes nothing.
    case sourcing
    /// The host decides what to do: a plan is being written. A call made here changes nothing.
    case strategizing
    /// The host does the work. A call made here may make and change things.
    case craft
    /// The host checks the work, and puts right what the checks found. A call made here may make and change things.
    case test

    /// Whether a call made in this phase may make and change things.
    public var changes: Bool { self == .craft || self == .test }

    /// Where an agent that lists nothing is available: while the work is done and checked.
    public static let unlisted: [AgentPhase] = [.craft, .test]

    /// `phases` as an entry says them: each once, in the order of a host's work.
    public static func ordered(_ phases: [AgentPhase]) -> [AgentPhase] { allCases.filter(phases.contains) }

    /// The list as a host shows it to a model and a person: "sourcing, strategizing, craft, test"; "no phase" when it
    /// is empty, an agent called only on a person's word.
    public static func statement(_ phases: [AgentPhase]) -> String {
        let listed = ordered(phases)
        return listed.isEmpty ? "no phase" : listed.map(\.rawValue).joined(separator: ", ")
    }
}
