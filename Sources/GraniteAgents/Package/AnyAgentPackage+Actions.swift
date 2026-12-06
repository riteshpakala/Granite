//  WHAT: A call held to its package's declared actions, at the one door every call passes (`AnyAgentPackage.perform`):
//        the fields the action it names requires, before anything runs; then its answer, filled with the action for a
//        package of one, and held to the action it says it did (`AgentAnswerCheck.actionProblems`).
//  PIN:  TWO REFUSALS, NO HOLD (2026-12-06). A call that names an action and leaves out a field it requires is refused as
//        `input` before it runs: the input schema, per action. An answer that breaks its declaration is refused as
//        `answer`: the package's own bug. Nothing waits, counts or cuts off, and no call is refused for its phase.
//  PIN:  THE FILL IS THE ONE CHANGE TO AN ANSWER'S BYTES. A package of one action whose input takes none is not asked to
//        say it: its answer gains `action` when it says none (a null `action` is none), and every other answer passes
//        byte for byte.

import Foundation

extension AnyAgentPackage {
    /// Whether the package takes an action (`actionField`).
    public var takesAction: Bool { schema.fields.contains { $0.name == Self.actionField } }

    /// The action a call's input names: its `action` when that is a string; nil for a call that names none.
    public func named(in input: Data) -> String? {
        guard case .object(let object)? = AgentJSON(data: input), case .string(let name)? = object[Self.actionField] else { return nil }
        return name
    }

    /// `output`'s value for a package: `O`'s schema read off its decoding, cut to the keys `actions` give or may give,
    /// in decoding order; `.object([])` when there are no actions.
    static func output<O: Decodable>(of type: O.Type, actions: [AgentAction]) -> GraniteSchema {
        guard !actions.isEmpty else { return .object([]) }
        let given = Set(actions.flatMap { $0.gives + $0.mayGive })
        return .object(GraniteSchema.of(type).fields.filter { given.contains($0.name) })
    }

    /// Refuses, as `input`, a call that names a declared action and leaves out a field it requires; a call that names
    /// none, or one no action declares, passes to its decoding.
    func requireActionFields(_ input: Data) throws {
        guard let name = named(in: input), let action = actions.first(where: { $0.name == name }), !action.required.isEmpty,
              case .object(let object)? = AgentJSON(data: input) else { return }
        let problems = action.required.filter { object[$0] == nil || object[$0] == .null }
            .map { "`\(name)` requires `\($0)`: the call left it out" }
        guard !problems.isEmpty else { return }
        let refusal = AgentRefusal(.input, problems)
        throw AgentPackageError.refused(word: word, refusal: refusal, said: "\(refusal)")
    }

    /// `output` held to the action it says it did, filled with the action first for a package of one whose input takes
    /// none; refused as `answer` when it breaks its declaration.
    func heldToActions(_ output: Data, input: Data, host: AgentHost) throws -> Data {
        guard case .object(var answer)? = AgentJSON(data: output) else {
            let refusal = AgentRefusal(.answer, "\(word) answered something that is not an object")
            throw AgentPackageError.refused(word: word, refusal: refusal, said: "\(refusal)")
        }
        var data = output
        if actions.count == 1, !takesAction, answer[Self.actionField] == nil || answer[Self.actionField] == .null {
            answer[Self.actionField] = .string(actions[0].name)
            data = AgentJSON.object(answer).data()
        }
        let problems = AgentAnswerCheck.actionProblems(in: answer, word: word, actions: actions, output: self.output,
                                                       named: named(in: input), phase: host.phase, phases: phases,
                                                       directory: host.directory)
        guard problems.isEmpty else {
            let refusal = AgentRefusal(.answer, problems)
            throw AgentPackageError.refused(word: word, refusal: refusal, said: "\(word)'s answer breaks its declared actions: \(refusal)")
        }
        return data
    }
}
