//  WHAT: One message between a host and an agent running somewhere else: a line of JSON, one key naming the
//        message. The conversation of `granite-agent/1`, which `Schema/GraniteAgent.md` sets out.
//
//            agent → host   {"hello": {"wire": "granite-agent/1", "pid": 4512, "answer": "granite-answer/1"}}
//            host → agent   {"perform": {"word": "plate", "input": {...}, "directory": "/p", "ask": "...", "model": true}}
//                           ("secrets": {"EXAMPLE_TOKEN": "..."} beside them only when the host holds some the package declares)
//            agent → host   {"note": "round 1: measured clean"}
//            agent → host   {"model": {"id": 1, "object": {"schema": {...}, "system": "...", "user": "...", ...}}}
//            host → agent   {"answer": {"id": 1, "object": {...}}}
//            agent → host   {"agent": {"id": 1, "word": "veil", "input": {...}}}      (a word the package `needs`)
//            host → agent   {"called": {"id": 1, "output": {...}}}   or   {"called": {"id": 1, "failed": "...", "refused": {...}}}
//            agent → host   {"output": {...}}   or   {"failed": "a sentence", "refused": {"kind": "call", "reasons": [...]}}
//            host → agent   {"cancel": {}}
//            agent → host   {"entries": [...]}   (only with --describe)
//
//  PIN:  ONE CALL, THEN GONE. A process answers one `perform` with exactly one `output` or `failed` and exits;
//        whatever it made to answer (a GPU device, a web page, a model's asks) goes with it.
//  PIN:  THE HOST'S END CLOSING IS NOT A CANCEL. It means the host sends nothing more: the call runs on and an
//        ask of the model is told there is no answer. `cancel`, or SIGTERM, cancels.
//  PIN:  A SECRET CROSSES ONCE, IN `perform`, AND IS NEVER SAID. A trace or a report of an unreadable line says a
//        perform's secrets by name alone (`said(_:limit:)`); nothing else on the wire carries a value.
//  PIN:  READ WHAT YOU KNOW. A field a reader does not know is ignored; a message it does not know ends the
//        call as a protocol failure. A new optional field is a minor change; anything else is a new major.

import Foundation

public enum AgentWire: Sendable, Equatable {
    /// The version every first line names, and the one major this build speaks.
    public static let version = "granite-agent/1"
    public static let major = 1

    case hello(Hello)
    case perform(Perform)
    case note(String)
    case model(ModelAsk)
    case answer(ModelAnswer)
    case agent(AgentCall)
    case called(AgentCalled)
    case output(AgentJSON)
    case failed(Failure)
    case cancel
    case entries([Entry])

    /// The agent's first line: what it speaks, and which process it is. `answer`: the answer standard its calls
    /// keep (`granite-answer/1`), so a host can tell a refusal from a fault; nil from a runner built before it.
    public struct Hello: Codable, Sendable, Equatable {
        public var wire: String
        public var pid: Int32?
        public var answer: String?
        public init(wire: String = AgentWire.version, pid: Int32? = nil, answer: String? = nil) {
            self.wire = wire; self.pid = pid; self.answer = answer
        }
    }

    /// Why a call was not answered: the sentence, and when it was a refusal, its kind and reasons. On the wire the
    /// sentence is `failed` and the refusal its sibling `refused`, so a reader that knows only the sentence reads it.
    public struct Failure: Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByStringInterpolation {
        public var message: String
        public var refusal: AgentRefusal?
        public init(_ message: String, refusal: AgentRefusal? = nil) { self.message = message; self.refusal = refusal }
        public init(stringLiteral value: String) { self.init(value) }
        public init(stringInterpolation: DefaultStringInterpolation) { self.init(String(stringInterpolation: stringInterpolation)) }
    }

    /// The one call a process answers.
    public struct Perform: Codable, Sendable, Equatable {
        public var word: String
        public var input: AgentJSON
        public var directory: String?
        public var ask: String?
        /// The phase of the host's work the call is made in (`AgentHost.phase`); sent only by a host that has phases,
        /// so a call without it is the line it always was.
        public var phase: AgentPhase?
        /// The person's files the host hands the call, absolute paths (`AgentHost.attachments`); sent only when there
        /// are some, so a call without them is the line it always was.
        public var attachments: [String]?
        /// The agent's own folder, kept by the host (`AgentHost.support`); sent only when the host offers one.
        public var support: String?
        /// Whether the host offers its model; an agent that asks without one is told so.
        public var model: Bool
        /// The agents the host will call for the run (`AgentHost.agents`), by word; sent only when it offers some, so a
        /// call without them is the line it always was.
        public var agents: [String]?
        /// The secrets the host holds for the agent, by name, values included (`AgentHost.secret(_:)`): only ones its
        /// package declares, sent only when there are some, so a call without them is the line it always was.
        public var secrets: AgentHostSecrets?
        public init(word: String, input: AgentJSON, directory: String? = nil, ask: String? = nil, phase: AgentPhase? = nil,
                    attachments: [String]? = nil, support: String? = nil, model: Bool = false, agents: [String]? = nil,
                    secrets: AgentHostSecrets? = nil) {
            self.word = word; self.input = input; self.directory = directory; self.ask = ask; self.phase = phase
            self.attachments = attachments; self.support = support; self.model = model; self.agents = agents; self.secrets = secrets
        }
    }

    /// What an agent asks the host's model, by an id its answer comes back under.
    public struct ModelAsk: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable { case object, text }
        public var id: Int
        public var kind: Kind
        /// JSON Schema, for an object.
        public var schema: AgentJSON?
        public var system: String
        public var user: String
        public var maxTokens: Int
        public var seconds: Double
        public init(id: Int, kind: Kind, schema: AgentJSON? = nil, system: String, user: String, maxTokens: Int, seconds: Double) {
            self.id = id; self.kind = kind; self.schema = schema; self.system = system; self.user = user
            self.maxTokens = maxTokens; self.seconds = seconds
        }
    }

    /// The host's answer to an ask: an object, text, or a sentence saying why there is none.
    public struct ModelAnswer: Codable, Sendable, Equatable {
        public var id: Int
        public var object: AgentJSON?
        public var text: String?
        public var error: String?
        public init(id: Int, object: AgentJSON? = nil, text: String? = nil, error: String? = nil) {
            self.id = id; self.object = object; self.text = text; self.error = error
        }
    }

    /// What an agent asks the host to call for it: another agent, by a word its package needs, under an id its answer
    /// comes back under.
    public struct AgentCall: Codable, Sendable, Equatable {
        public var id: Int
        public var word: String
        public var input: AgentJSON
        public init(id: Int, word: String, input: AgentJSON) { self.id = id; self.word = word; self.input = input }
    }

    /// The host's answer to an `agent` call: the called agent's output, or why there is none (its sentence, and its
    /// refusal when it was one), under the call's id.
    public struct AgentCalled: Codable, Sendable, Equatable {
        public var id: Int
        public var output: AgentJSON?
        public var failed: String?
        public var refused: AgentRefusal?
        public init(id: Int, output: AgentJSON? = nil, failed: String? = nil, refused: AgentRefusal? = nil) {
            self.id = id; self.output = output; self.failed = failed; self.refused = refused
        }
    }

    /// The message's key, as the line names it.
    public var kind: String {
        switch self {
        case .hello: return "hello"
        case .perform: return "perform"
        case .note: return "note"
        case .model: return "model"
        case .answer: return "answer"
        case .agent: return "agent"
        case .called: return "called"
        case .output: return "output"
        case .failed: return "failed"
        case .cancel: return "cancel"
        case .entries: return "entries"
        }
    }

    /// Every message's key, in the order a call says them.
    public static let kinds = ["hello", "perform", "note", "model", "answer", "agent", "called", "output", "failed", "cancel", "entries"]
}
