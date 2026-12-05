import Foundation

/// A package agent with its type erased, as a roster keeps it: what it is called and takes, and a call that
/// takes JSON and answers JSON. Made where the type is known, in the package's record, so an app that never
/// imports the package can still run it.
public struct AnyAgentPackage: Sendable {
    /// The `Input` field a host fills with the folder it works in, and does not show a model.
    public static let directoryField = "directory"

    public let word: String
    public let summary: String
    /// The module that declares it.
    public let module: String
    /// Its type, as `Module.Type`.
    public let type: String
    /// What its `Input` takes, read off its own decoding.
    public let schema: GraniteSchema
    /// The lines it says beside its fields.
    public let fields: [String: String]
    /// How many calls run at once; nil: no bound.
    public let lanes: Int?
    /// How to use it well, in its own words: what a host puts in its prompt when the agent is asked for.
    public let guide: String
    /// What it makes, and where (`GraniteAgentPackage.makes`).
    public let makes: [AgentMake]
    /// What it reads of the person's files, as UTType identifiers (`GraniteAgentPackage.takes`): a host hands a call
    /// only the attachments whose type conforms to one.
    public let takes: [String]
    /// What it keeps between calls, in its own sentence (`GraniteAgentPackage.keeps`): a host that says one places a
    /// folder for it and offers it as `AgentHost.support`.
    public let keeps: String?
    /// The agents it calls, each by its word (`GraniteAgentPackage.needs`): a host offers the ones it can serve as
    /// `AgentHost.agents`.
    public let needs: [AgentNeed]
    /// The phases of a host's work in which its model may call it on its own choice (`GraniteAgentPackage.phases`),
    /// each once, in the order of the work.
    public let phases: [AgentPhase]
    /// What must be true of the machine for a call to work (`GraniteAgentPackage.requires`).
    public let requires: [AgentRequirement]
    private let call: @Sendable (Data, AgentHost) async throws -> Data

    public init<P: GraniteAgentPackage>(_ package: P.Type) {
        word = P.word
        summary = P.summary
        type = String(reflecting: P.self)
        module = type.split(separator: ".").first.map(String.init) ?? type
        schema = GraniteSchema.of(P.Input.self)
        fields = P.fields
        lanes = P.lanes
        guide = P.guide
        makes = P.makes
        takes = P.takes
        keeps = P.keeps
        needs = P.needs
        phases = AgentPhase.ordered(P.phases)
        requires = P.requires
        call = { data, host in try await Self.perform(P.self, data, host: host) }
    }

    /// A package described rather than linked: what an entry says of it (`AgentWire.Entry`), and a call that runs
    /// wherever the package lives. `RemoteAgent` makes one whose call runs a process of its own.
    public init(word: String, summary: String, module: String, type: String, schema: GraniteSchema, fields: [String: String],
                lanes: Int?, guide: String, makes: [AgentMake] = [], takes: [String] = [], keeps: String? = nil,
                needs: [AgentNeed] = [], phases: [AgentPhase] = AgentPhase.unlisted, requires: [AgentRequirement] = [],
                perform: @escaping @Sendable (Data, AgentHost) async throws -> Data) {
        self.word = word
        self.summary = summary
        self.module = module
        self.type = type
        self.schema = schema
        self.fields = fields
        self.lanes = lanes
        self.guide = guide
        self.makes = makes
        self.takes = takes
        self.keeps = keeps
        self.needs = needs
        self.phases = AgentPhase.ordered(phases)
        self.requires = requires
        call = perform
    }

    /// Whether the package takes the host's folder (`directoryField`).
    public var takesDirectory: Bool {
        guard case .object(let fields) = schema else { return false }
        return fields.contains { $0.name == Self.directoryField }
    }

    /// Runs one call: the input decoded, the run hosted on the package's own center and offered `host`, the
    /// output encoded. Cancelling the awaiting task cancels the run.
    public func perform(_ input: Data, host: AgentHost = .none) async throws -> Data {
        try await call(input, host)
    }

    private static func perform<P: GraniteAgentPackage>(_ package: P.Type, _ data: Data, host offered: AgentHost) async throws -> Data {
        let input: P.Input
        do {
            input = try JSONDecoder().decode(P.Input.self, from: data)
        } catch {
            throw AgentPackageError.input(word: P.word, reason: "\(error)")
        }
        let host = await MainActor.run { AgentPackageHost<P>.shared() }
        let id = "\(P.word)-\(UUID().uuidString.prefix(8).lowercased())"
        // The tap before the run, so no event is missed; it ends with the run.
        let tap = host.executable.events(key: id)
        let heard = Task { () -> [P.Event] in
            var events: [P.Event] = []
            for await event in tap { events.append(event) }
            return events
        }
        // PIN: the run sees only the agents its package declares; a call to any other is its own fault, never sent.
        let narrowed = offered.serving(offered.agents.map { DeclaredAgents(offered: $0, caller: P.word, needs: P.needs.map(\.word)) })
        let call = AgentPackageCall(id: id, input: input, host: narrowed)
        do {
            _ = try await host.executable.perform(call)
        } catch {
            heard.cancel()
            // What the run threw, not the engine's sentence about it: a refusal keeps its kind.
            let original = call.thrown.take() ?? error
            if original is CancellationError { throw original }
            if let refusal = AgentRefusal.of(original) {
                throw AgentPackageError.refused(word: P.word, refusal: refusal, said: "\(original)")
            }
            throw original
        }
        guard let output = P.output(from: await heard.value) else { throw AgentPackageError.noOutput(word: P.word) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(output)
        // PIN: opt-in, then the rule (`AgentAnswer`): an answer that conforms is held to the standard and stamped.
        guard output is any AgentAnswer else { return data }
        guard case .object(let object)? = AgentJSON(data: data) else {
            let refusal = AgentRefusal(.answer, "\(P.word) answered something that is not an object")
            throw AgentPackageError.refused(word: P.word, refusal: refusal, said: "\(refusal)")
        }
        // PIN: a call made where nothing changes is held to it only when the agent listed that phase; one the host
        // called there on a person's word made no such promise.
        let quiet = offered.phase.flatMap { P.phases.contains($0) && !$0.changes ? $0 : nil }
        let problems = AgentAnswerCheck.problems(in: object, word: P.word, makes: P.makes, directory: offered.directory, quiet: quiet)
        guard problems.isEmpty else {
            let refusal = AgentRefusal(.answer, problems)
            throw AgentPackageError.refused(word: P.word, refusal: refusal, said: "\(P.word)'s answer breaks \(AgentAnswerStandard.format): \(refusal)")
        }
        return AgentJSON.object(AgentAnswerCheck.stamped(object, word: P.word)).data()
    }
}
