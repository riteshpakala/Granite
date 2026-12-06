//  WHAT: Whether an agent's actions and references keep their declaration, one sentence per broken rule: names, the
//        `action` field's choices, what each reads and requires, where each is the default, what each makes and gives,
//        and each table's source, rows and what they set. Run on every entry at install, and in an agent's own tests.
//  PIN:  DATA ALONE, BUT FOR TWO RULES. Every rule reads the entry (`problems(_ entry:)`), so a host checks a runner it
//        cannot link. `problems(of:)` adds the two only a linked type can show: an Output that is not an `AgentAnswer`,
//        and a walk that stopped under a given key (`GraniteSchema.stops(of:)`).
//  PIN:  NOTHING DECLARED, NOTHING SAID (2026-12-06). An agent with no actions and no references has no problems, even
//        one whose input has an `action` field of its own: it answers as it always did.

import Foundation

/// The rules an agent's declared actions and references keep, said one sentence each.
public enum AgentActionCheck {
    static let wordPattern = #"^[a-z][a-z0-9-]*$"#

    /// Every way the declaration breaks, one sentence each; empty when it keeps it. `schema` is the input's, `output` the
    /// keys its actions give as the Output's decoding reads them.
    public static func problems(word: String, schema: GraniteSchema, makes: [AgentMake], phases: [AgentPhase],
                                actions: [AgentAction], references: [AgentReference], output: GraniteSchema) -> [String] {
        guard !actions.isEmpty || !references.isEmpty else { return [] }
        var problems: [String] = []
        let fields = schema.fields
        let taken = Set(fields.map(\.name))
        let names = actions.map(\.name)

        if !actions.isEmpty {
            // Names and the `action` field.
            var seen: Set<String> = []
            for name in names {
                if !isWord(name) { problems.append("`\(name)` is not one lowercase word: an action is named as a word is") }
                if !seen.insert(name).inserted { problems.append("two actions are called `\(name)`: each name is said once") }
            }
            if let field = fields.first(where: { $0.name == AnyAgentPackage.actionField }) {
                var choices: [String] = []
                if case .choice(let values) = field.schema {
                    choices = values
                    for value in values where !names.contains(value) {
                        problems.append("`action` offers `\(value)`, which no action declares")
                    }
                    for action in actions where !choices.contains(action.name) && action.defaultIn.isEmpty {
                        problems.append("`\(action.name)` is not among `action`'s choices and is the default in no phase: no call can reach it")
                    }
                } else {
                    problems.append("`action` is not a choice: an input that takes an action reads it as a `CaseIterable` `String` enum whose cases are its actions")
                }
                if field.required {
                    for action in actions where !action.defaultIn.isEmpty {
                        problems.append("`action` is required, so no call leaves it out, and `\(action.name)` is the default in \(AgentPhase.statement(action.defaultIn)): a required `action` has no defaults")
                    }
                }
            } else if actions.count > 1 {
                problems.append("the input takes no `action`, so \(word) declares one action, and it declares \(actions.count)")
            } else if let only = actions.first, !only.defaultIn.isEmpty {
                problems.append("`\(only.name)` is the default in \(AgentPhase.statement(only.defaultIn)), and every call does it: the input takes no `action`")
            }

            let kinds = Set(makes.map(\.kind))
            let referenceNames = Set(references.map(\.name))
            let outputFields = output.fields.map(\.name)
            for action in actions {
                let name = action.name
                // What it reads and requires.
                var flagged: Set<String> = []
                for (verb, list) in [("reads", action.reads ?? []), ("requires", action.required)] {
                    for field in list {
                        if let said = hostOrSelf(field) {
                            problems.append("`\(name)` \(verb) `\(field)`, which \(said)")
                            flagged.insert(field)
                        } else if !taken.contains(field) {
                            problems.append("`\(name)` \(verb) `\(field)`, which the input does not take")
                            flagged.insert(field)
                        }
                    }
                }
                if let reads = action.reads {
                    for field in action.required where !reads.contains(field) && !flagged.contains(field) {
                        problems.append("`\(name)` requires `\(field)` and does not read it: a required field is one it reads")
                    }
                }
                // Where it is the default.
                for phase in action.defaultIn {
                    if !phases.contains(phase) {
                        problems.append("`\(name)` is the default in `\(phase.rawValue)`, which \(word) does not list (it lists \(AgentPhase.statement(phases)))")
                    } else if action.effect == .acts && !phase.changes {
                        problems.append("`\(name)` acts and is the default in `\(phase.rawValue)`, where a call changes nothing")
                    }
                }
                // What it makes.
                for kind in action.makes {
                    if !kinds.contains(kind) { problems.append("`\(name)` makes `\(kind)`, which \(word) does not declare in `makes`") }
                    if action.effect == .looks { problems.append("`\(name)` looks and makes `\(kind)`: a call that changes nothing makes nothing") }
                }
                // What it gives.
                var given: Set<String> = []
                var twice: Set<String> = []
                for key in action.gives + action.mayGive {
                    if !given.insert(key).inserted {
                        if twice.insert(key).inserted { problems.append("`\(name)` gives `\(key)` twice: a key is given always or maybe, once") }
                        continue
                    }
                    if AgentAnswerStandard.reserved.contains(key) {
                        problems.append("`\(name)` gives `\(key)`, which the answer standard reserves")
                    } else if !outputFields.contains(key) {
                        problems.append("`\(name)` gives `\(key)`, which its Output does not carry as its decoding reads it")
                    }
                }
                // What it knows.
                for reference in action.knows where !referenceNames.contains(reference) {
                    problems.append("`\(name)` knows `\(reference)`, which \(word) does not declare in `references`")
                }
            }
            let everyGiven = Set(actions.flatMap { $0.gives + $0.mayGive })
            for key in outputFields where !everyGiven.contains(key) {
                problems.append("`output` carries `\(key)`, which no action gives")
            }
        }

        // References.
        var seenReferences: Set<String> = []
        for reference in references {
            let name = reference.name
            if !isWord(name) { problems.append("`\(name)` is not one lowercase word: a reference is named as a word is") }
            if !isWord(reference.by) { problems.append("`\(name)`'s `by` is not one lowercase word") }
            if !seenReferences.insert(name).inserted { problems.append("two references are called `\(name)`") }
            if reference.from.isEmpty { problems.append("`\(name)` is read from nowhere: `from` names `ask` or input fields") }
            let keys = reference.rows.map(\.key)
            for field in reference.from where field != AgentReference.ask {
                if let said = hostOrSelf(field) {
                    problems.append("`\(name)` is read from `\(field)`, which \(said)")
                } else if !taken.contains(field) {
                    problems.append("`\(name)` is read from `\(field)`, which the input does not take")
                } else if let choices = choices(of: fields.first { $0.name == field }?.schema), Set(choices) != Set(keys) {
                    problems.append("`\(name)` is read from `\(field)`, whose choices are \(listed(choices)), and its rows are keyed \(listed(keys)): one row per choice")
                }
            }
            var seenKeys: Set<String> = []
            var twiceKeys: Set<String> = []
            for key in keys {
                if key.isEmpty { problems.append("`\(name)` has a row with no key"); continue }
                if !seenKeys.insert(key).inserted, twiceKeys.insert(key).inserted { problems.append("`\(name)` has two rows keyed `\(key)`") }
            }
            let knowing = actions.filter { $0.knows.contains(name) }
            for row in reference.rows {
                for top in row.answers.keys.sorted() {
                    for action in knowing where !(action.gives + action.mayGive).contains(top) {
                        problems.append("`\(name)` row `\(row.key)` answers `\(top)`, which `\(action.name)` does not give")
                    }
                    guard let value = row.answers[top], let field = output.fields.first(where: { $0.name == top }) else { continue }
                    problems += field.schema.problems(in: value, at: top, word: word, part: true).map { "`\(name)` row `\(row.key)`: " + $0 }
                }
            }
            if knowing.isEmpty { problems.append("`\(name)` is known by no action") }
        }
        return problems
    }

    /// `problems(word:…)` for a package as a roster holds it.
    public static func problems(_ package: AnyAgentPackage) -> [String] {
        problems(word: package.word, schema: package.schema, makes: package.makes, phases: package.phases, actions: package.actions,
                 references: package.references, output: package.output)
    }

    /// [] for a worker. For a package, a missing field is read as AnyAgentPackage reads it: schema `.object([])`,
    /// makes [], phases `AgentPhase.unlisted`, actions [], references [], output `.object([])`.
    public static func problems(_ entry: AgentWire.Entry) -> [String] {
        guard entry.kind == .package else { return [] }
        return problems(word: entry.word, schema: entry.schema ?? .object([]), makes: entry.makes ?? [],
                        phases: AgentPhase.ordered(entry.phases ?? AgentPhase.unlisted), actions: entry.actions ?? [],
                        references: entry.references ?? [], output: entry.output ?? .object([]))
    }

    /// `problems(AnyAgentPackage(P.self))`, plus the two rules only the linked type can show: an Output that is not an
    /// `AgentAnswer`, and a given key whose walk stopped short.
    public static func problems<P: GraniteAgentPackage>(of package: P.Type) -> [String] {
        var problems = problems(AnyAgentPackage(P.self))
        guard !P.actions.isEmpty else { return problems }
        if !(P.Output.self is any AgentAnswer.Type) {
            problems.append("\(P.word) declares actions, and its Output is not an `AgentAnswer`: an answer held to an action is a `granite-answer/1` answer")
        }
        let stops = GraniteSchema.stops(of: P.Output.self)
        var seen: Set<String> = []
        for key in P.actions.flatMap({ $0.gives + $0.mayGive }) where seen.insert(key).inserted {
            guard let path = stops.first(where: { $0 == key || $0.hasPrefix(key + ".") || $0.hasPrefix(key + "[") }) else { continue }
            problems.append("`\(key)` is read only up to `\(path)`: a value there cannot be made from nothing, so conform its type to `GraniteSchemaPlaceholder`")
        }
        return problems
    }

    static func isWord(_ text: String) -> Bool { text.range(of: wordPattern, options: .regularExpression) != nil }

    /// What a field that is not the call's to give is, as a sentence ends: `directory` is the host's, `action` names
    /// the action itself; nil for any other.
    private static func hostOrSelf(_ field: String) -> String? {
        switch field {
        case AnyAgentPackage.directoryField: return "is the host's"
        case AnyAgentPackage.actionField: return "names the action itself"
        default: return nil
        }
    }

    /// A choice's values, or a list of a choice's; nil for any other schema.
    private static func choices(of schema: GraniteSchema?) -> [String]? {
        switch schema {
        case .choice(let values)?, .array(.choice(let values))?: return values
        default: return nil
        }
    }

    /// Names in backticks, joined by ", ".
    private static func listed(_ names: [String]) -> String { names.map { "`\($0)`" }.joined(separator: ", ") }
}
