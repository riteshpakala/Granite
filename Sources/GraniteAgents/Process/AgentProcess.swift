//  WHAT: The host's side of `granite-agent/1`: one call to an agent in a process of its own. The runner is
//        spawned, handed the call, its notes passed to the host, its asks answered by the host's model and its calls
//        of the agents it needs made by the host's agents, its output taken, and the process reaped, with what it
//        took measured.
//  PIN:  ONE PROCESS, ONE CALL, THEN RELEASED. Nothing of a call outlives it: the GPU device, the web page, the
//        model's asks are the process's, and the process is gone when the answer is in. A call that will not
//        end is ended: cancelling sends `cancel` and SIGTERM to its group, and SIGKILL follows the grace.
//  PIN:  SECRETS GO OVER STDIN. The secrets the host holds for the agent ride the `perform` line on the process's
//        stdin, never its arguments or its environment, which other processes of the person's can read.
//  PIN:  THE ENVIRONMENT IS READ WHEN A PROCESS STARTS. A host that learns its environment late (a login shell's
//        PATH, read after launch) hands a provider, asked at every start, so an agent finds the tools the person
//        has (`gh`, `hf`) whenever the host has learned where they are. A dictionary is one that never changes.

#if os(macOS)
import Foundation

public struct AgentProcess: Sendable {
    public let executable: URL
    private let provided: @Sendable () -> [String: String]

    /// The environment a process started now is given: the host's, as it stands, and `GRANITE_AGENT`.
    public var environment: [String: String] {
        var environment = provided()
        environment["GRANITE_AGENT"] = "1"
        return environment
    }

    public init(executable: URL, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.init(executable: executable, environment: { environment })
    }

    /// A process whose environment is asked of `environment` at every start.
    public init(executable: URL, environment: @escaping @Sendable () -> [String: String]) {
        self.executable = executable
        provided = environment
    }

    /// What the executable carries, as `--describe` says it: nothing is made to say it.
    public func describe() async throws -> [AgentWire.Entry] {
        let child = try AgentChild(executable: executable, arguments: ["--describe"], directory: nil, environment: environment)
        child.channel.close()
        for await message in child.channel.messages {
            if case .entries(let entries) = message {
                _ = await child.exited()
                return entries
            }
        }
        let ended = await child.exited()
        throw AgentRemoteError.ended(word: executable.lastPathComponent, status: AgentChild.describe(ended.status), log: child.log)
    }

    /// One call to `word` in a process of its own, its notes and asks served from `host`; `cost` hears what the
    /// process took once it is reaped. Cancelling the awaiting task ends the process.
    public func perform(word: String, input: Data, host: AgentHost,
                        cost: (@Sendable (AgentProcessCost) -> Void)? = nil) async throws -> Data {
        guard let json = AgentJSON(data: input) else { throw AgentRemoteError.unreadable(word: word, reason: "the input is not JSON") }
        let directory = host.directory.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let child = try AgentChild(executable: executable, arguments: [], directory: directory, environment: environment)
        let call = AgentWire.Perform(word: word, input: json, directory: host.directory, ask: host.ask, phase: host.phase,
                                     attachments: host.attachments.isEmpty ? nil : host.attachments, support: host.support,
                                     model: host.model != nil, agents: host.agents.map(\.words),
                                     secrets: host.held.isEmpty ? nil : host.held)
        let asks = AskCount()
        let result = await withTaskCancellationHandler {
            await Self.serve(child, word: word, call: call, host: host, asks: asks)
        } onCancel: {
            try? child.channel.send(.cancel)
            child.terminate()
        }
        // The call is over: its stdin ends, and a process that answered exits at once. One that does not is ended.
        child.channel.close()
        let stragglers = DispatchWorkItem { child.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: stragglers)
        let ended = await child.exited()
        stragglers.cancel()
        cost?(child.cost(ended, asks: asks.value))
        switch result {
        case .success(let data):
            return data
        case .failure(let error):
            if Task.isCancelled { throw CancellationError() }
            if case AgentRemoteError.ended = error {
                throw AgentRemoteError.ended(word: word, status: AgentChild.describe(ended.status), log: child.log)
            }
            throw error
        }
    }

    private static func serve(_ child: AgentChild, word: String, call: AgentWire.Perform, host: AgentHost,
                              asks counted: AskCount) async -> Result<Data, Error> {
        var sent = false
        var standard = false
        var asks: [Task<Void, Never>] = []
        defer { asks.forEach { $0.cancel() } }
        for await message in child.channel.messages {
            switch message {
            case .hello(let hello):
                guard hello.wire.hasPrefix("granite-agent/"), Int(hello.wire.split(separator: "/").last ?? "") == AgentWire.major else {
                    return .failure(AgentRemoteError.unreadable(word: word, reason: "it speaks \(hello.wire), and this host \(AgentWire.version)"))
                }
                guard !sent else { continue }
                sent = true
                standard = hello.answer != nil
                do { try child.channel.send(.perform(call)) } catch {
                    return .failure(AgentRemoteError.unreadable(word: word, reason: "the call could not be sent: \(error)"))
                }
            case .note(let line):
                host.note(line)
            case .model(let ask):
                counted.add()
                asks.append(Task {
                    let answer = await Self.answer(ask, host: host)
                    try? child.channel.send(.answer(answer))
                })
            case .agent(let call):
                asks.append(Task {
                    let called = await Self.called(call, host: host)
                    try? child.channel.send(.called(called))
                })
            case .output(let json):
                return .success(json.data())
            case .failed(let failure):
                // A runner that keeps the answer standard says a refusal as one; anything else it says is a fault.
                if let refusal = failure.refusal {
                    return .failure(AgentRemoteError.refused(word: word, refusal: refusal, message: failure.message))
                }
                return .failure(standard ? AgentRemoteError.fault(word: word, message: failure.message)
                                         : AgentRemoteError.failed(word: word, message: failure.message))
            default:
                return .failure(AgentRemoteError.unreadable(word: word, reason: "it said `\(message.kind)` during a call"))
            }
        }
        return .failure(AgentRemoteError.ended(word: word, status: "", log: ""))
    }

    /// The asks one call made of the host's model, counted as they came.
    final class AskCount: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    /// What the host's agents answered one call: the output, or why there is none, a refusal kept as one.
    static func called(_ call: AgentWire.AgentCall, host: AgentHost) async -> AgentWire.AgentCalled {
        guard let agents = host.agents, agents.words.contains(call.word) else {
            return .init(id: call.id, failed: "this host does not call `\(call.word)`", refused: AgentRefusal(.host, "this host does not call `\(call.word)`"))
        }
        do {
            let data = try await agents.call(call.word, input: call.input.data())
            guard let output = AgentJSON(data: data) else { return .init(id: call.id, failed: "`\(call.word)` answered something that is not JSON") }
            return .init(id: call.id, output: output)
        } catch AgentRemoteError.refused(_, let refusal, let message) {
            return .init(id: call.id, failed: message, refused: refusal)
        } catch AgentPackageError.refused(_, let refusal, let said) {
            return .init(id: call.id, failed: said, refused: refusal)
        } catch AgentHostError.agent(_, let refusal, let message) {
            return .init(id: call.id, failed: message, refused: refusal)
        } catch {
            return .init(id: call.id, failed: "\(error)", refused: AgentRefusal.of(error))
        }
    }

    /// The host's model's answer to one ask, or a sentence saying why there is none.
    static func answer(_ ask: AgentWire.ModelAsk, host: AgentHost) async -> AgentWire.ModelAnswer {
        guard let model = host.model else { return .init(id: ask.id, error: "this host has no model loaded") }
        do {
            switch ask.kind {
            case .object:
                let data = try await model.object(schema: ask.schema?.data() ?? Data("{}".utf8), system: ask.system, user: ask.user,
                                                  maxTokens: ask.maxTokens, seconds: ask.seconds)
                guard let object = AgentJSON(data: data) else { return .init(id: ask.id, error: "the model's answer is not JSON") }
                return .init(id: ask.id, object: object)
            case .text:
                return .init(id: ask.id, text: try await model.text(system: ask.system, user: ask.user, maxTokens: ask.maxTokens, seconds: ask.seconds))
            }
        } catch {
            return .init(id: ask.id, error: "\(error)")
        }
    }
}
#endif
