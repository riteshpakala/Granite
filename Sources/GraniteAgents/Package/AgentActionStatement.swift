//  WHAT: An agent's actions and tables in the words a host shows them: one line for its model's specs (`line`), and the
//        whole declaration for where the agent is used (`said`). Read off the entry alone, the same for every host.
//  PIN:  THE AGENT'S OWN STATEMENT, AS `AgentPhase.statement` IS (2026-12-06). A host places these words and adds none
//        of its own about what an action does: every word comes from a declared name, effect, phase, key or row.

import Foundation

/// An agent's declared actions and tables, said as a host shows them.
public enum AgentActionStatement {
    /// The line a host's specs carry after where the agent is available; "" when it declares no actions.
    public static func line(_ package: AnyAgentPackage) -> String {
        guard !package.actions.isEmpty else { return "" }
        let field = actionField(package)
        let choices = choices(field)
        var head: String
        if let field {
            head = "Actions, by `action`"
            if !field.required {
                head += package.actions.contains { !$0.defaultIn.isEmpty } ? " (left out, the phase's default)" : " (left out, the agent's choice)"
            }
            head += ": "
        } else {
            head = "Every call: "
        }
        // Actions that say the same and require nothing are said once, where the first is.
        var units: [(names: [String], required: [String], clauses: String)] = []
        for action in package.actions {
            var clauses = [action.effect.rawValue]
            if let defaults = defaults(action, choices: choices) { clauses.append(defaults) }
            if let gives = gives(action) { clauses.append(gives) }
            let said = clauses.joined(separator: "; ")
            if action.required.isEmpty, let index = units.firstIndex(where: { $0.required.isEmpty && $0.clauses == said }) {
                units[index].names.append(action.name)
            } else {
                units.append(([action.name], action.required, said))
            }
        }
        var line = head + units.map { unit in
            unit.names.joined(separator: ", ") + (unit.required.isEmpty ? "" : "(" + unit.required.joined(separator: ", ") + ")")
                + " (" + unit.clauses + ")"
        }.joined(separator: "; ") + "."
        for reference in package.references {
            line += " Knows \(reference.name) by \(reference.by), read from \(from(reference))" + setting(reference, output: package.output)
                + ": " + reference.rows.map(\.key).joined(separator: ", ") + "."
        }
        return line
    }

    /// The whole declaration, said where the agent is used; "" when it declares no actions. `named` is the name the
    /// host's model calls it by.
    public static func said(_ package: AnyAgentPackage, named: String) -> String {
        guard !package.actions.isEmpty else { return "" }
        let field = actionField(package)
        let choices = choices(field)
        var lines = [field == nil ? "What every call does, as \(named) declares it:" : "What each `action` does, as \(named) declares it:"]
        for action in package.actions {
            var clauses = [action.effect.rawValue]
            if let defaults = defaults(action, choices: choices) { clauses.append(defaults) }
            if let reads = action.reads { clauses.append(reads.isEmpty ? "reads no field" : "reads " + reads.joined(separator: ", ")) }
            if !action.required.isEmpty { clauses.append("requires " + action.required.joined(separator: ", ")) }
            if !action.knows.isEmpty { clauses.append("knows " + action.knows.joined(separator: ", ")) }
            if !action.makes.isEmpty { clauses.append("makes " + action.makes.joined(separator: ", ")) }
            if let gives = gives(action) { clauses.append(gives) }
            lines.append("- \(action.name): " + clauses.joined(separator: "; "))
        }
        for reference in package.references {
            let rows = reference.rows.map { row -> String in
                let parts = ordered(Array(row.answers.keys), by: package.output.fields.map(\.name)).compactMap { top -> String? in
                    guard let value = row.answers[top] else { return nil }
                    guard case .object(let object) = value else { return "\(top) \(text(value))" }
                    let order = package.output.fields.first { $0.name == top }?.schema.fields.map(\.name) ?? []
                    let fields = ordered(Array(object.keys), by: order).compactMap { key in object[key].map { "\(key) \(text($0))" } }
                    return fields.isEmpty ? top : "\(top) " + fields.joined(separator: ", ")
                }
                return parts.isEmpty ? row.key : "\(row.key) sets " + parts.joined(separator: ", ")
            }
            lines.append("\(reference.name), by \(reference.by), read from \(from(reference)): " + rows.joined(separator: "; ") + ".")
        }
        return lines.joined(separator: "\n")
    }

    private static func actionField(_ package: AnyAgentPackage) -> GraniteSchema.Field? {
        package.schema.fields.first { $0.name == AnyAgentPackage.actionField }
    }

    private static func choices(_ field: GraniteSchema.Field?) -> [String] {
        if case .choice(let values)? = field?.schema { return values }
        return []
    }

    /// "default in craft", or "only as the default in test" for one no call can name; nil when it is the default nowhere.
    private static func defaults(_ action: AgentAction, choices: [String]) -> String? {
        guard !action.defaultIn.isEmpty else { return nil }
        return (choices.contains(action.name) ? "default in " : "only as the default in ") + AgentPhase.statement(action.defaultIn)
    }

    /// "gives spec, folder, plan?": the keys it gives, then those it may give, marked; nil when it gives none.
    private static func gives(_ action: AgentAction) -> String? {
        let keys = action.gives + action.mayGive.map { $0 + "?" }
        return keys.isEmpty ? nil : "gives " + keys.joined(separator: ", ")
    }

    /// "the ask or `like`".
    private static func from(_ reference: AgentReference) -> String {
        reference.from.map { $0 == AgentReference.ask ? "the ask" : "`\($0)`" }.joined(separator: " or ")
    }

    /// ", setting spec page, appearance": the keys its rows set, the top ones in `output`'s order and the fields of each
    /// in its schema's; "" when no row sets any.
    private static func setting(_ reference: AgentReference, output: GraniteSchema) -> String {
        var tops: [String: Set<String>] = [:]
        var objects: Set<String> = []
        for row in reference.rows {
            for (top, value) in row.answers {
                if tops[top] == nil { tops[top] = [] }
                if case .object(let object) = value {
                    objects.insert(top)
                    tops[top, default: []].formUnion(object.keys)
                }
            }
        }
        guard !tops.isEmpty else { return "" }
        let parts = ordered(Array(tops.keys), by: output.fields.map(\.name)).map { top -> String in
            let fields = tops[top] ?? []
            guard objects.contains(top), !fields.isEmpty else { return top }
            let order = output.fields.first { $0.name == top }?.schema.fields.map(\.name) ?? []
            return "\(top) " + ordered(Array(fields), by: order).joined(separator: ", ")
        }
        return ", setting " + parts.joined(separator: ", ")
    }

    /// `keys` in `order`, then those it does not order, alphabetically.
    private static func ordered(_ keys: [String], by order: [String]) -> [String] {
        let present = Set(keys)
        let known = order.filter(present.contains)
        return known + present.subtracting(known).sorted()
    }

    /// A value as the said form writes it: a string raw, anything else compact JSON with sorted keys.
    private static func text(_ value: AgentJSON) -> String {
        if case .string(let string) = value { return string }
        return String(decoding: value.data(), as: UTF8.self)
    }
}
