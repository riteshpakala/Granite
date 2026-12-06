import Foundation
import XCTest
@testable import GraniteAgents

/// An agent in a process of its own, for one call: described without being made, called with its notes and
/// asks served from the host, failing and crashing with a sentence, cancelled and gone, and measured.
final class AgentProcessTests: XCTestCase {
    /// The runner fixture this test target builds beside it.
    static var runner: URL {
        let beside = Bundle(for: AgentProcessTests.self).bundleURL.deletingLastPathComponent().appendingPathComponent("AgentRunnerFixture")
        if FileManager.default.isExecutableFile(atPath: beside.path) { return beside }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return root.appendingPathComponent(".build/debug/AgentRunnerFixture")
    }

    private final class Notes: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.withLock { lines.append(line) } }
        var all: [String] { lock.withLock { lines } }
    }

    private final class Spent: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: AgentProcessCost?
        func set(_ cost: AgentProcessCost) { lock.withLock { kept = cost } }
        var cost: AgentProcessCost? { lock.withLock { kept } }
    }

    private func said(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testTheRunnerSaysWhatItCarriesWithoutMakingIt() async throws {
        let entries = try await AgentProcess(executable: Self.runner).describe()
        XCTAssertEqual(entries.map(\.word), ["parrot"])
        XCTAssertEqual(entries.first?.module, "AgentRunnerFixture")
        XCTAssertEqual(entries.first?.schema?.fields.map(\.name), ["text", "notes", "askModel", "delay", "crash", "fail", "fault", "callAgent", "env", "echoSecret", "directory"],
                       "the schema crossed in its own order")
        XCTAssertEqual(entries.first?.guide, "Give it text; it says it back.")
        XCTAssertEqual(entries.first?.takes, ["public.image"], "what it reads of the person's files, said without running it")
        XCTAssertEqual(entries.first?.keeps, "the lines it has said")
        XCTAssertEqual(entries.first?.needs, [AgentNeed(word: "echo", why: "says the text back")], "and what it needs")
        XCTAssertEqual(entries.first?.phases, [.sourcing, .craft, .test], "where its host's model may call it on its own choice")
        XCTAssertEqual(entries.first?.requires, [.internet], "and what it requires of the machine")
        XCTAssertEqual(entries.first?.secrets, [AgentSecret(name: "PARROT_TOKEN", why: "says it was handed one", url: "https://example.com/tokens")],
                       "and the secrets it may ask for")
    }

    /// A secret the host holds crosses the pipe in `perform`, never the process's arguments or environment; the runner
    /// hands the run only what its package declares, and what the run says back has the value withheld.
    func testASecretCrossesThePipeAndNeverComesBack() async throws {
        let value = "tok-0123456789abcdef"
        let process = AgentProcess(executable: Self.runner)
        let host = AgentHost(secrets: ["PARROT_TOKEN": value, "OTHER_TOKEN": "other-0123456789"])
        let used = try await process.perform(word: "parrot", input: Data(#"{"text": "hi", "env": "PARROT_TOKEN"}"#.utf8), host: host)
        let answer = try said(used)
        XCTAssertEqual(answer["secrets"] as? [String], ["PARROT_TOKEN"], "the runner hands the run what its package declares")
        XCTAssertEqual(answer["secretLength"] as? Int, value.count, "and the value crossed")
        XCTAssertNil(answer["envSaid"], "never in the process's environment")
        // A slash, a quote and a backslash, which an encoder writes escaped, come back withheld as well.
        for value in [value, "AKIAexample/key+0123456789=", #"pa"ss\0123456789"#] {
            let echoed = try await process.perform(word: "parrot", input: Data(#"{"text": "hi", "echoSecret": true}"#.utf8),
                                                   host: AgentHost(secrets: ["PARROT_TOKEN": value]))
            XCTAssertFalse(String(decoding: echoed, as: UTF8.self).contains(value), "nothing of \(value) comes back")
            XCTAssertEqual(try said(echoed)["secretSaid"] as? String, "[secret PARROT_TOKEN]", value)
        }
        let alone = try await process.perform(word: "parrot", input: Data(#"{"text": "hi"}"#.utf8), host: .none)
        XCTAssertNil(try said(alone)["secrets"], "a host that holds none sends none")
    }

    /// The phase of the host's work rides the call across the pipe, and a host that has none sends none.
    func testThePhaseOfTheHostsWorkCrossesTheWire() async throws {
        let called = try await AgentProcess(executable: Self.runner).perform(
            word: "parrot", input: Data(#"{"text": "hi"}"#.utf8), host: AgentHost(phase: .sourcing))
        XCTAssertEqual(try said(called)["phase"] as? String, "sourcing")
        let alone = try await AgentProcess(executable: Self.runner).perform(word: "parrot", input: Data(#"{"text": "hi"}"#.utf8), host: .none)
        XCTAssertNil(try said(alone)["phase"], "a host with no phases says none")
    }

    /// A host that learns its environment after it made the process (a login shell's PATH) is asked at every start.
    func testAProcessIsGivenTheEnvironmentAsItStandsWhenItStarts() async throws {
        let learned = Notes()
        let process = AgentProcess(executable: Self.runner, environment: {
            var environment = ProcessInfo.processInfo.environment
            environment["PARROT_SAYS"] = learned.all.last ?? "nothing yet"
            return environment
        })
        let input = Data(#"{"text": "hi", "env": "PARROT_SAYS"}"#.utf8)
        let first = try await process.perform(word: "parrot", input: input, host: .none)
        XCTAssertEqual(try said(first)["envSaid"] as? String, "nothing yet")
        learned.add("the login path")
        let second = try await process.perform(word: "parrot", input: input, host: .none)
        XCTAssertEqual(try said(second)["envSaid"] as? String, "the login path", "the same process value, a later start, what the host knows by then")
        let marked = try await process.perform(word: "parrot", input: Data(#"{"text": "hi", "env": "GRANITE_AGENT"}"#.utf8), host: .none)
        XCTAssertEqual(try said(marked)["envSaid"] as? String, "1", "and every start is still told it is an agent's")
        XCTAssertEqual(AgentProcess(executable: Self.runner, environment: ["A": "b"]).environment, ["A": "b", "GRANITE_AGENT": "1"])
    }

    func testOneCallInAProcessOfItsOwn() async throws {
        let notes = Notes(), spent = Spent()
        let folder = FileManager.default.temporaryDirectory
        let picture = folder.appendingPathComponent("beach.png").path
        let support = folder.appendingPathComponent("agent-support/Parrot").path
        let host = AgentHost(directory: folder.path, ask: "say it", attachments: [picture], support: support,
                             model: FakeHostModel(answer: #"{"n": 4}"#), note: { notes.add($0) })
        let output = try await AgentProcess(executable: Self.runner).perform(
            word: "parrot", input: Data(#"{"text": "hi", "notes": 2, "askModel": true}"#.utf8), host: host, cost: { spent.set($0) })
        let answer = try said(output)
        XCTAssertEqual(answer["said"] as? String, "hi")
        XCTAssertEqual(answer["modelSaid"] as? Int, 4, "the runner asked this host's model across the pipe")
        XCTAssertEqual(answer["ask"] as? String, "say it")
        XCTAssertEqual(answer["hostDirectory"] as? String, folder.path)
        XCTAssertEqual(answer["attachments"] as? [String], [picture], "the person's file crossed the wire beside the input")
        XCTAssertEqual(answer["support"] as? String, support, "and the folder of its own")
        let pid = try XCTUnwrap(answer["pid"] as? Int)
        XCTAssertNotEqual(Int32(pid), getpid(), "it ran in a process of its own")
        XCTAssertEqual(kill(pid_t(pid), 0), -1, "and the process is gone")
        XCTAssertEqual(notes.all, ["note 1", "note 2"])
        let cost = try XCTUnwrap(spent.cost)
        XCTAssertEqual(cost.status, "exit 0")
        XCTAssertGreaterThan(cost.peakBytes, 1_000_000)
        XCTAssertTrue(cost.sentence.hasPrefix("released · peak "), cost.sentence)
        XCTAssertEqual(cost.asks, 1, "the host counts the asks it answered")
    }

    /// A runner calls the agent it needs through this host, across the pipe, and a refusal from that agent comes back
    /// to it as the host's.
    func testARunnerCallsTheAgentItNeedsThroughTheHost() async throws {
        let agents = TableAgents(["echo": { data in
            guard case .object(let call)? = AgentJSON(data: data), case .string(let text)? = call["text"] else { return Data() }
            return try JSONEncoder().encode(text + " " + text)
        }])
        let output = try await AgentProcess(executable: Self.runner).perform(
            word: "parrot", input: Data(#"{"text": "hi", "callAgent": true}"#.utf8), host: AgentHost(agents: agents))
        XCTAssertEqual(try said(output)["agentSaid"] as? String, "hi hi")
        XCTAssertEqual(agents.called, ["echo"])

        let refusing = TableAgents(["echo": { _ in throw AgentRemoteError.refused(word: "echo", refusal: AgentRefusal(.input, "no text"), message: "no text") }])
        do {
            _ = try await AgentProcess(executable: Self.runner).perform(
                word: "parrot", input: Data(#"{"text": "hi", "callAgent": true}"#.utf8), host: AgentHost(agents: refusing))
            XCTFail("echo refused")
        } catch AgentRemoteError.refused(_, let refusal, let message) {
            XCTAssertEqual(refusal.kind, .host, "echo's refusal is the host's, to parrot")
            XCTAssertTrue(message.contains("`echo` refused (input): no text"), message)
        }
    }

    /// A refusal crosses the wire with its kind and reasons, in the agent's own sentence.
    func testARefusalIsTheAgentsSentenceWithItsKind() async throws {
        do {
            _ = try await AgentProcess(executable: Self.runner).perform(word: "parrot", input: Data(#"{"text": "x", "fail": true}"#.utf8), host: .none)
            XCTFail("it was told to fail")
        } catch AgentRemoteError.refused(let word, let refusal, let message) {
            XCTAssertEqual(word, "parrot")
            XCTAssertEqual(message, "told to fail")
            XCTAssertEqual(refusal, AgentRefusal(.call, "told to fail: leave out `fail`"))
        }
    }

    /// From a runner that keeps the answer standard, an error that is no refusal is the agent's fault.
    func testAFaultIsNotARefusal() async throws {
        do {
            _ = try await AgentProcess(executable: Self.runner).perform(word: "parrot", input: Data(#"{"text": "x", "fault": true}"#.utf8), host: .none)
            XCTFail("it was told to break")
        } catch AgentRemoteError.fault(let word, let message) {
            XCTAssertEqual(word, "parrot")
            XCTAssertEqual(message, "it broke")
        }
    }

    func testACrashEndsTheCallWithHowItEnded() async throws {
        do {
            _ = try await AgentProcess(executable: Self.runner).perform(word: "parrot", input: Data(#"{"text": "x", "crash": true}"#.utf8), host: .none)
            XCTFail("it was told to crash")
        } catch AgentRemoteError.ended(let word, let status, let log) {
            XCTAssertEqual(word, "parrot")
            XCTAssertEqual(status, "signal 6", "abort()")
            XCTAssertTrue(log.contains("this line must not reach the wire"), "the end of its stderr: \(log)")
        }
    }

    func testCancellingTheCallEndsTheProcess() async throws {
        let notes = Notes()
        let call = Task {
            try await AgentProcess(executable: Self.runner).perform(word: "parrot", input: Data(#"{"text": "x", "delay": 30}"#.utf8),
                                                                    host: AgentHost(note: { notes.add($0) }))
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        let started = Date()
        call.cancel()
        do {
            _ = try await call.value
            XCTFail("it was cancelled")
        } catch is CancellationError {}
        XCTAssertLessThan(Date().timeIntervalSince(started), 3, "a cancel does not wait out the run")
    }

    func testARosterEntryCallsAProcessAndChecksFirst() async throws {
        let entries = try await AgentProcess(executable: Self.runner).describe()
        let roster = GraniteRoster(RemoteAgent.entries(entries, executable: Self.runner))
        let parrot = try XCTUnwrap(roster.package("parrot"))
        XCTAssertEqual(parrot.summary, "says its text back, in a process of its own.")
        let notes = Notes()
        let output = try await parrot.perform(Data(#"{"text": "via the roster"}"#.utf8), host: AgentHost(note: { notes.add($0) }))
        XCTAssertEqual(try said(output)["said"] as? String, "via the roster")
        XCTAssertTrue(notes.all.last?.hasPrefix("released · peak ") == true, "the host hears what the process took: \(notes.all)")
        struct Changed: Error {}
        let refused = GraniteRoster(RemoteAgent.entries(entries, executable: Self.runner, check: { throw Changed() }))
        do {
            _ = try await refused.package("parrot")!.perform(Data(#"{"text": "x"}"#.utf8))
            XCTFail("the check refused it")
        } catch is Changed {}
    }
}
