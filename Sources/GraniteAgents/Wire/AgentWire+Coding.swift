import Foundation

extension AgentWire: Codable {
    private enum Key: String, CodingKey { case hello, perform, note, model, answer, agent, called, output, failed, refused, cancel, entries }
    private struct Empty: Codable {}

    public init(from decoder: Decoder) throws {
        let keyed = try decoder.container(keyedBy: Key.self)
        if let value = try keyed.decodeIfPresent(Hello.self, forKey: .hello) { self = .hello(value) }
        else if let value = try keyed.decodeIfPresent(Perform.self, forKey: .perform) { self = .perform(value) }
        else if let value = try keyed.decodeIfPresent(String.self, forKey: .note) { self = .note(value) }
        else if let value = try keyed.decodeIfPresent(ModelAsk.self, forKey: .model) { self = .model(value) }
        else if let value = try keyed.decodeIfPresent(ModelAnswer.self, forKey: .answer) { self = .answer(value) }
        else if let value = try keyed.decodeIfPresent(AgentCall.self, forKey: .agent) { self = .agent(value) }
        else if let value = try keyed.decodeIfPresent(AgentCalled.self, forKey: .called) { self = .called(value) }
        else if keyed.contains(.output) { self = .output(try keyed.decode(AgentJSON.self, forKey: .output)) }
        else if let value = try keyed.decodeIfPresent(String.self, forKey: .failed) {
            self = .failed(Failure(value, refusal: try? keyed.decodeIfPresent(AgentRefusal.self, forKey: .refused)))
        }
        else if keyed.contains(.cancel) { self = .cancel }
        else if let value = try keyed.decodeIfPresent([Entry].self, forKey: .entries) { self = .entries(value) }
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "a message is one of \(AgentWire.kinds.joined(separator: ", "))"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var keyed = encoder.container(keyedBy: Key.self)
        switch self {
        case .hello(let value): try keyed.encode(value, forKey: .hello)
        case .perform(let value): try keyed.encode(value, forKey: .perform)
        case .note(let value): try keyed.encode(value, forKey: .note)
        case .model(let value): try keyed.encode(value, forKey: .model)
        case .answer(let value): try keyed.encode(value, forKey: .answer)
        case .agent(let value): try keyed.encode(value, forKey: .agent)
        case .called(let value): try keyed.encode(value, forKey: .called)
        case .output(let value): try keyed.encode(value, forKey: .output)
        case .failed(let value):
            try keyed.encode(value.message, forKey: .failed)
            try keyed.encodeIfPresent(value.refusal, forKey: .refused)
        case .cancel: try keyed.encode(Empty(), forKey: .cancel)
        case .entries(let value): try keyed.encode(value, forKey: .entries)
        }
    }

    /// The message as one line of JSON, newline included.
    public func line() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(0x0A)
        return data
    }

    /// The message one line holds.
    public static func read(_ line: Data) throws -> AgentWire {
        try JSONDecoder().decode(AgentWire.self, from: line)
    }

    /// A line as a trace or a report may say it, at most `limit` bytes of it: a perform's secrets by name alone, their
    /// values withheld. A line that names `secrets` and does not read as JSON is said by its length alone.
    public static func said(_ line: Data, limit: Int) -> String {
        guard line.range(of: Data(#""secrets""#.utf8)) != nil else { return String(decoding: line.prefix(limit), as: UTF8.self) }
        guard var object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            return "(a line of \(line.count) bytes that names secrets, withheld)"
        }
        if var perform = object["perform"] as? [String: Any], let secrets = perform["secrets"] {
            perform["secrets"] = (secrets as? [String: Any]).map { $0.mapValues { _ in "withheld" } } ?? "withheld"
            object["perform"] = perform
        }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data.prefix(limit), as: UTF8.self)
    }
}
