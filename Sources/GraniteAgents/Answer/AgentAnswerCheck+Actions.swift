//  WHAT: An answer held to the action it says it did, for a package that declares actions: the action named and one it
//        declares, the one the call asked for or its phase's default, an acting one never from a quiet phase it lists,
//        every key it gives present and typed as its Output's decoding reads it, no own key it does not give, and for
//        one that looks, no file in the host's folder and nothing made.
//  PIN:  TOP CLOSED, BELOW OPEN (2026-12-06). An answer's own keys are exactly what its action gives or may give, each
//        typed as its Output's decoding reads it. Below the top, a key the schema does not name passes: a dictionary
//        probes as `{}`, and a walk that stopped names only part of an object. A missed field is untyped, never refused.
//  PIN:  NULL IS ABSENT, IN EVERY RULE (2026-12-06). A runner in another language, or an Output with its own `encode`,
//        writes a nil optional as null: an own key whose value is null is no key, so another action's key, null,
//        passes.
//  PIN:  NOT HELD: the fields a call gave that its action does not read; an answer against a reference's row (a call's
//        own fields win over the ask); what a call did off the machine (as for a quiet phase); and the `action` key of an
//        agent that declares no actions.

import Foundation

extension AgentAnswerCheck {
    /// Every way `answer` breaks the action it says it did, one sentence each; empty when it keeps it. `named` is the
    /// action the call's input named (nil: none); `phase` the phase the call was made in; `phases` those its package lists.
    public static func actionProblems(in answer: [String: AgentJSON], word: String, actions: [AgentAction], output: GraniteSchema,
                                      named: String?, phase: AgentPhase?, phases: [AgentPhase], directory: String?) -> [String] {
        guard !actions.isEmpty else { return [] }
        let declared = listed(actions.map(\.name))
        let said: String
        switch answer[AnyAgentPackage.actionField] {
        case nil, .null?: return ["`action` is missing: \(word) declares \(declared), and an answer names the one it did"]
        case .string(let name)?: said = name
        default: return ["`action` is not a string: it names the one of \(word)'s actions the call did"]
        }
        guard let action = actions.first(where: { $0.name == said }) else {
            return ["`action` is `\(said)`, which is not one of \(word)'s actions: \(declared)"]
        }
        var problems: [String] = []
        if let named, named != said, actions.contains(where: { $0.name == named }) {
            problems.append("`action` is `\(said)`, and the call asked for `\(named)`")
        }
        let listedPhase = phase.flatMap { phases.contains($0) ? $0 : nil }
        if named == nil, let listedPhase {
            let defaults = actions.filter { $0.defaultIn.contains(listedPhase) }.map(\.name)
            if !defaults.isEmpty, !defaults.contains(said) {
                problems.append("`action` is `\(said)`, and a call that names no action, made in `\(listedPhase.rawValue)`, does \(either(defaults))")
            }
        }
        if action.effect == .acts, let listedPhase, !listedPhase.changes {
            problems.append("`action` is `\(said)`, which acts, and the call was made in `\(listedPhase.rawValue)`, where a call to \(word) changes nothing")
        }
        for key in action.gives where answer[key] == nil || answer[key] == .null {
            problems.append("`\(said)` gives `\(key)`, and the answer carries none")
        }
        let given = action.gives + action.mayGive
        for key in answer.keys.sorted() where answer[key] != .null && !AgentAnswerStandard.reserved.contains(key) && !given.contains(key) {
            problems.append("`\(key)` is not a key `\(said)` gives: it gives " + (given.isEmpty ? "no key of its own" : listed(given)))
        }
        for key in given {
            guard let value = answer[key], value != .null, let field = output.fields.first(where: { $0.name == key }) else { continue }
            problems += field.schema.problems(in: value, at: key, word: word)
        }
        if action.effect == .looks {
            if let directory, case .array(let items)? = answer["paths"] {
                let folder = resolved(".", under: directory)
                let inside = Set(items.compactMap { item -> String? in
                    guard case .string(let path) = item else { return nil }
                    return resolved(path, under: directory)
                }).filter { $0 == folder || $0.hasPrefix(folder + "/") }
                for path in inside.sorted() {
                    problems.append("`paths` names \(path), in the host's folder: `\(said)` looks, and a call for it changes nothing")
                }
            }
            if case .array(let made)? = answer["made"] {
                for (index, item) in made.enumerated() {
                    guard case .object(let object) = item else { continue }
                    let state = text(object["state"]) ?? AgentMade.State.written.rawValue
                    if [AgentMade.State.written, .rewritten, .removed].map(\.rawValue).contains(state) {
                        problems.append("`made[\(index)]` was \(state), and `\(said)` looks: a call for it makes nothing")
                    }
                }
            }
        }
        let makes = action.makes.isEmpty ? "nothing" : listed(action.makes)
        for key in ["made", "expected"] {
            guard case .array(let items)? = answer[key] else { continue }
            for (index, item) in items.enumerated() {
                guard case .object(let object) = item, let kind = text(object["kind"]), !action.makes.contains(kind) else { continue }
                problems.append("`\(key)[\(index)]` is a `\(kind)`, and `\(said)` makes \(makes)")
            }
        }
        return problems
    }

    /// Names in backticks, joined by ", ".
    private static func listed(_ names: [String]) -> String { names.map { "`\($0)`" }.joined(separator: ", ") }

    /// Names in backticks, the last joined by " or ": "`site`, `restyle` or `sections`".
    private static func either(_ names: [String]) -> String {
        let quoted = names.map { "`\($0)`" }
        guard quoted.count > 1 else { return quoted.joined() }
        return quoted.dropLast().joined(separator: ", ") + " or " + quoted[quoted.count - 1]
    }

    private static func text(_ value: AgentJSON?) -> String? {
        if case .string(let text)? = value { return text }
        return nil
    }
}
