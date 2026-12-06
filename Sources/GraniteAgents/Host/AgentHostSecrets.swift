//  WHAT: The secrets a host holds for one agent, by name (`EXAMPLE_TOKEN`), and their values: what a host hands a call beside
//        its input (`AgentHost.secret(_:)`), and what `perform` carries on the wire when there are some.
//  PIN:  HANDED, NEVER SAID. A value never enters a call's input, an answer, a note, a log or a record. Printing, dumping
//        or tracing these says the names alone, and a run's host withholds a value from whatever the run says back
//        (`withheld(_:)`): a run that echoes one by mistake answers `[secret EXAMPLE_TOKEN]` in its place.
//  PIN:  OVER THE PIPE, NEVER ARGV. A host hands them to a runner in `perform`, on its stdin: never on a command line or in
//        the runner's environment, which other processes of the person's can read.

import Foundation

/// The secrets a host holds for one agent, by name, said everywhere by their names alone.
public struct AgentHostSecrets: Sendable, Equatable, Codable, ExpressibleByDictionaryLiteral, CustomStringConvertible,
                                CustomDebugStringConvertible, CustomReflectable {
    private let values: [String: String]

    /// The values by name; an empty value is no secret, and is left out.
    public init(_ values: [String: String]) { self.values = values.filter { !$0.value.isEmpty } }

    public init(dictionaryLiteral elements: (String, String)...) {
        self.init(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }

    /// No secrets: what a host that holds none offers.
    public static let none = AgentHostSecrets([:])

    /// The names held, sorted.
    public var names: [String] { values.keys.sorted() }

    public var isEmpty: Bool { values.isEmpty }

    /// One value, by name; nil when none is held by that name.
    public subscript(name: String) -> String? { values[name] }

    /// The secrets among `names` alone: what a host hands a package that declares those.
    public func only(_ names: [String]) -> AgentHostSecrets { AgentHostSecrets(values.filter { names.contains($0.key) }) }

    /// Whether `text` holds any value held here.
    public func said(in text: String) -> Bool { values.values.contains { text.contains($0) } }

    /// `text` with every value held here said as `[secret NAME]`, the longest first, so a value inside another is not
    /// split.
    public func withheld(_ text: String) -> String {
        values.sorted { $0.value.count > $1.value.count }.reduce(text) { text, held in
            text.contains(held.value) ? text.replacingOccurrences(of: held.value, with: "[secret \(held.key)]") : text
        }
    }

    /// `data` with every value withheld from its strings and keys, when it is JSON (as text otherwise); the same bytes
    /// when it says none.
    ///
    /// PIN: READ, THEN COMPARED (2026-12-06). JSON is decoded before it is searched: an encoder writes `"` and `\` as
    /// escapes, and Foundation's writes `/` as `\/`, so a value holding one never appears in the bytes as it is held.
    public func withheld(_ data: Data) -> Data {
        guard !isEmpty else { return data }
        if let json = AgentJSON(data: data) {
            let said = withheld(json)
            return said == json ? data : said.data()
        }
        let text = String(decoding: data, as: UTF8.self)
        return said(in: text) ? Data(withheld(text).utf8) : data
    }

    /// `json` with every value withheld from its strings and keys.
    public func withheld(_ json: AgentJSON) -> AgentJSON {
        switch json {
        case .string(let text): return .string(withheld(text))
        case .array(let items): return .array(items.map(withheld))
        case .object(let object):
            return .object(Dictionary(object.map { (withheld($0.key), withheld($0.value)) }, uniquingKeysWith: { first, _ in first }))
        case .null, .bool, .integer, .number: return json
        }
    }

    // On the wire: an object of names to values, in `perform` alone.
    public init(from decoder: Decoder) throws { self.init(try decoder.singleValueContainer().decode([String: String].self)) }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }

    // Said, the names alone.
    public var description: String { names.isEmpty ? "no secrets" : "secrets " + names.joined(separator: ", ") }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["names": names], displayStyle: .struct) }
}
