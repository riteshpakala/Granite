//  WHAT: Whether a call for an action changes anything: the closed pair a host shows its model and the answer check holds.
//  PIN:  LOOKS MEANS NOTHING CHANGES (2026-12-06). No file in the host's folder and nothing off the machine, in any
//        phase; what it keeps under `support` is its own. The check sees the files (`AgentAnswerCheck.actionProblems`);
//        the rest is its promise, as a quiet phase's is (`AgentPhase`).

import Foundation

/// Whether a call for an action changes anything.
public enum AgentEffect: String, Codable, Sendable, CaseIterable, Hashable {
    /// Changes nothing: no file in the host's folder, nothing outside the machine.
    case looks
    /// Makes or changes things: files in the host's folder (its `makes`), or something off the machine (a push).
    case acts

    /// Whether a call for it may make and change things.
    public var changes: Bool { self == .acts }
}
