//  WHAT: Whether a JSON value is what a schema says, one sentence per way it is not: what the answer check holds a given
//        key to (`AgentAnswerCheck.actionProblems`), and the declaration check a reference row (`AgentActionCheck`).
//  PIN:  READ AS THE DECODING READS (2026-12-06). `number` admits an integer, since `JSONEncoder` writes 12.0 as 12 and
//        `AgentJSON` reads that back as an integer; null is absent; an object with no fields is a dictionary, which
//        probes as `{}`, so it admits any object. A whole value names no key its schema does not; a part (`part`, a
//        reference's row) demands no field and names none the schema does not.

import Foundation

extension GraniteSchema {
    /// Every way `value` is not what this schema says, one sentence each, at `path`; `word` names who gives it.
    /// `part`: a part of a value, as a reference's row sets it: no field is demanded, and a key the schema does not
    /// name is one of the ways.
    public func problems(in value: AgentJSON, at path: String, word: String, part: Bool = false) -> [String] {
        switch (self, value) {
        case (.any, _), (.string, .string), (.integer, .integer), (.number, .integer), (.number, .number), (.boolean, .bool):
            return []
        case (.choice(let values), .string(let said)):
            return values.contains(said) ? [] : ["`\(path)` is `\(said)`, where \(word) gives \(expected)"]
        case (.array(let element), .array(let items)):
            return items.enumerated().flatMap { index, item in
                element.problems(in: item, at: "\(path)[\(index)]", word: word, part: part)
            }
        case (.object(let fields), .object(let object)):
            var problems: [String] = []
            for field in fields {
                let inner = path.isEmpty ? field.name : "\(path).\(field.name)"
                guard let found = object[field.name], found != .null else {
                    if field.required && !part { problems.append("`\(inner)` is missing, which \(word) gives") }
                    continue
                }
                problems += field.schema.problems(in: found, at: inner, word: word, part: part)
            }
            if part && !fields.isEmpty {
                let named = Set(fields.map(\.name))
                for key in object.keys.sorted() where !named.contains(key) {
                    problems.append("`\(path.isEmpty ? key : "\(path).\(key)")` is not a field \(word) gives")
                }
            }
            return problems
        default:
            return ["`\(path)` is \(Self.found(value)), where \(word) gives \(expected)"]
        }
    }

    /// What this schema admits, as a sentence's object: "a string", "one of `a`, `b`".
    private var expected: String {
        switch self {
        case .string: return "a string"
        case .integer: return "an integer"
        case .number: return "a number"
        case .boolean: return "a boolean"
        case .choice(let values): return "one of " + values.map { "`\($0)`" }.joined(separator: ", ")
        case .array: return "a list"
        case .object: return "an object"
        case .any: return "anything"
        }
    }

    /// What `value` is, as a sentence names it.
    private static func found(_ value: AgentJSON) -> String {
        switch value {
        case .null: return "null"
        case .bool: return "a boolean"
        case .integer: return "an integer"
        case .number: return "a number"
        case .string: return "a string"
        case .array: return "a list"
        case .object: return "an object"
        }
    }
}
