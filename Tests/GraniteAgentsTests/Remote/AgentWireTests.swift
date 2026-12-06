import Foundation
import XCTest
@testable import GraniteAgents

/// The wire's messages and an agent's description read back exactly as they were written, schema included.
final class AgentWireTests: XCTestCase {
    func testASchemaReadsBackWithItsOrderAndItsAny() throws {
        let schema = GraniteSchema.object([
            .init(name: "zeta", schema: .string, required: true),
            .init(name: "alpha", schema: .array(.choice(["a", "b"])), required: false),
            .init(name: "nested", schema: .object([.init(name: "n", schema: .integer, required: true)]), required: false),
            .init(name: "loose", schema: .any, required: false),
            .init(name: "ratio", schema: .number, required: false),
            .init(name: "on", schema: .boolean, required: false),
        ])
        let data = try JSONEncoder().encode(schema)
        XCTAssertEqual(try JSONDecoder().decode(GraniteSchema.self, from: data), schema)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""schema":"any""#), "`.any` is said as itself")
        XCTAssertEqual(GraniteSchema.of(EchoPackage.Input.self), try JSONDecoder().decode(GraniteSchema.self, from: try JSONEncoder().encode(GraniteSchema.of(EchoPackage.Input.self))))
    }

    func testEveryMessageIsOneLineThatReadsBack() throws {
        let messages: [AgentWire] = [
            .hello(.init(pid: 42)),
            .perform(.init(word: "echo", input: .object(["text": .string("hi"), "times": .integer(2)]), directory: "/p", ask: "say hi",
                           attachments: ["/captures/beach.png"], support: "/support/Echo", model: true)),
            .note("working"),
            .model(.init(id: 1, kind: .object, schema: .object(["type": .string("object")]), system: "s", user: "u", maxTokens: 16, seconds: 5)),
            .answer(.init(id: 1, object: .object(["n": .integer(3)]))),
            .answer(.init(id: 2, error: "no model")),
            .agent(.init(id: 1, word: "veil", input: .object(["action": .string("seal")]))),
            .called(.init(id: 1, output: .object(["id": .string("c1f8")]))),
            .called(.init(id: 2, failed: "no picture", refused: AgentRefusal(.input, "no picture"))),
            .output(.object(["said": .string("hi"), "ratio": .number(0.5), "none": .null, "list": .array([.bool(true)])])),
            .failed("it broke"),
            .cancel,
            .entries([AgentWire.Entry(.package(AnyAgentPackage(EchoPackage.self)))]),
        ]
        XCTAssertEqual(messages.map(\.kind), AgentWire.kinds.filter { $0 != "answer" }.flatMap {
            $0 == "model" ? ["model", "answer", "answer"] : $0 == "called" ? ["called", "called"] : [$0]
        })
        for message in messages {
            let line = try message.line()
            XCTAssertEqual(line.last, 0x0A)
            XCTAssertEqual(line.filter { $0 == 0x0A }.count, 1, "one line: \(message.kind)")
            XCTAssertEqual(try AgentWire.read(line.dropLast()), message)
        }
        XCTAssertEqual(String(decoding: try AgentWire.hello(.init(pid: 7)).line(), as: UTF8.self), #"{"hello":{"pid":7,"wire":"granite-agent/1"}}"# + "\n")
    }

    /// What a host hands a call beside its input is sent only when it hands something, so a call without it is the
    /// line it always was, byte for byte.
    func testAttachmentsAndTheSupportFolderAreSentOnlyWhenOffered() throws {
        let bare = AgentWire.perform(.init(word: "echo", input: .object(["text": .string("hi")]), directory: "/p", model: false))
        XCTAssertEqual(String(decoding: try bare.line(), as: UTF8.self),
                       #"{"perform":{"directory":"/p","input":{"text":"hi"},"model":false,"word":"echo"}}"# + "\n")
        let offered = AgentWire.perform(.init(word: "echo", input: .object([:]), attachments: ["/c/a.png"], support: "/s/Echo"))
        let text = String(decoding: try offered.line(), as: UTF8.self)
        XCTAssertTrue(text.contains(#""attachments":["/c/a.png"]"#), text)
        XCTAssertTrue(text.contains(#""support":"/s/Echo""#), text)
        guard case .perform(let read) = try AgentWire.read(Data(#"{"perform":{"word":"echo","input":{},"model":false}}"#.utf8)) else { return XCTFail() }
        XCTAssertNil(read.attachments, "a host from before them reads as offering none")
        XCTAssertNil(read.support)
        XCTAssertNil(read.agents, "and no agents")
        let calling = AgentWire.perform(.init(word: "needy", input: .object([:]), agents: ["veil"]))
        XCTAssertTrue(String(decoding: try calling.line(), as: UTF8.self).contains(#""agents":["veil"]"#))
        XCTAssertNil(read.phase, "and no phase")
        let phased = AgentWire.perform(.init(word: "web", input: .object([:]), phase: .strategizing))
        XCTAssertEqual(String(decoding: try phased.line(), as: UTF8.self),
                       #"{"perform":{"input":{},"model":false,"phase":"strategizing","word":"web"}}"# + "\n")
        guard case .perform(let phasedRead) = try AgentWire.read(try phased.line()) else { return XCTFail() }
        XCTAssertEqual(phasedRead.phase, .strategizing, "the phase of the host's work reads back")
    }

    /// A sign-in and a secret read back as they were written, about no file, and a secret holds no value.
    func testASigninAndASecretInteractionReadBack() throws {
        let signin = AgentInteraction.signin(url: "https://example.com/device", code: "WDJB-MJHT", title: "Sign in to Example")
        let secret = AgentInteraction.secret(SignerPackage.token, keep: .once, title: "Example token")
        for interaction in [signin, secret, .preview(["a.png"], title: "A")] {
            XCTAssertEqual(try JSONDecoder().decode(AgentInteraction.self, from: JSONEncoder().encode(interaction)), interaction)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        XCTAssertEqual(String(decoding: try encoder.encode(signin), as: UTF8.self),
                       #"{"code":"WDJB-MJHT","kind":"signin","title":"Sign in to Example","url":"https://example.com/device"}"#)
        XCTAssertEqual(String(decoding: try encoder.encode(secret), as: UTF8.self),
                       #"{"keep":"once","kind":"secret","name":"SIGNER_TOKEN","title":"Example token","url":"https://example.com/settings/tokens","why":"signs the example CLI in"}"#)
        XCTAssertEqual(signin.paths, [], "about no file")
        XCTAssertEqual(secret.keep, .once)
        XCTAssertNil(AgentInteraction.secret(SignerPackage.token).keep, "nil is stored: what a host does when the answer says nothing")
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(secret)) as? [String: Any]).keys
        XCTAssertTrue(Set(keys).isSubset(of: AgentInteraction.secretKeys), "a secret carries its own keys alone")
    }

    /// An answer written before these kinds reads as it was, and says itself again byte for byte.
    func testAnAnswerFromBeforeReadsAsItWas() throws {
        let line = #"{"kind":"preview","paths":["cards/a.png","cards/b.png"],"title":"the cards"}"#
        let read = try JSONDecoder().decode(AgentInteraction.self, from: Data(line.utf8))
        XCTAssertEqual(read, .preview(["cards/a.png", "cards/b.png"], title: "the cards"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        XCTAssertEqual(String(decoding: try encoder.encode(read), as: UTF8.self), line)
        struct Old: AgentAnswer, Equatable { var paths: [String]; var interactions: [AgentInteraction] }
        let answer = #"{"format":"granite-answer/1","agent":{"word":"maker"},"paths":["cards/a.png"],"interactions":[{"kind":"preview","paths":["cards/a.png"]}]}"#
        XCTAssertEqual(try JSONDecoder().decode(Old.self, from: Data(answer.utf8)), Old(paths: ["cards/a.png"], interactions: [.preview(["cards/a.png"])]))
        XCTAssertEqual(AgentInteraction(kind: "preview", paths: ["a.png"], title: "A"), .preview(["a.png"], title: "A"), "the old initializer is the same")
    }

    /// What the host holds for an agent crosses in `perform` only when it holds some, and a trace or a report says it by
    /// name alone.
    func testSecretsAreSentOnlyWhenHeldAndSaidByNameAlone() throws {
        let value = "tok-0123456789abcdef"
        let bare = AgentWire.perform(.init(word: "signer", input: .object([:]), secrets: nil))
        XCTAssertEqual(String(decoding: try bare.line(), as: UTF8.self), #"{"perform":{"input":{},"model":false,"word":"signer"}}"# + "\n",
                       "a call without them is the line it always was")
        let held = AgentWire.perform(.init(word: "signer", input: .object([:]), secrets: ["SIGNER_TOKEN": value]))
        let line = try held.line()
        XCTAssertEqual(String(decoding: line, as: UTF8.self),
                       #"{"perform":{"input":{},"model":false,"secrets":{"SIGNER_TOKEN":"\#(value)"},"word":"signer"}}"# + "\n")
        guard case .perform(let read) = try AgentWire.read(line) else { return XCTFail() }
        XCTAssertEqual(read.secrets?["SIGNER_TOKEN"], value, "the value crosses, once")
        guard case .perform(let old) = try AgentWire.read(Data(#"{"perform":{"word":"signer","input":{},"model":false}}"#.utf8)) else { return XCTFail() }
        XCTAssertNil(old.secrets, "a host from before them reads as holding none")
        let said = AgentWire.said(line.dropLast(), limit: 300)
        XCTAssertFalse(said.contains(value), said)
        XCTAssertTrue(said.contains(#""secrets":{"SIGNER_TOKEN":"withheld"}"#), said)
        XCTAssertEqual(AgentWire.said(Data(#"{"perform":{"secrets":{"A":"\#(value)"}"#.utf8), limit: 300),
                       "(a line of 50 bytes that names secrets, withheld)", "a broken line that names them is said by its length")
        XCTAssertEqual(AgentWire.said(Data(#"{"note":"hi"}"#.utf8), limit: 5), #"{"not"#, "any other line as it was, cut at the limit")
    }

    /// A secret the host holds reaches `context.host.secret` across the wire, and nothing the agent says back over it
    /// holds the value.
    @MainActor
    func testASecretReachesTheRunAcrossTheWireAndNeverComesBack() async throws {
        let value = "tok-0123456789abcdef"
        let roster = GraniteRoster([.package(AnyAgentPackage(SignerPackage.self))])
        func serve(_ perform: AgentWire.Perform) async -> [AgentWire] {
            let (host, agent) = MemoryChannel.pair()
            let served = Task { await AgentServer.serve(agent, roster: roster) }
            var heard: [AgentWire] = []
            for await message in host.messages {
                heard.append(message)
                switch message {
                case .hello: try? host.send(.perform(perform))
                case .model(let ask): try? host.send(.answer(.init(id: ask.id, text: "ok")))
                case .agent(let call): try? host.send(.called(.init(id: call.id, output: call.input)))
                case .output, .failed: host.close()
                default: break
                }
                if case .output = message { break }
                if case .failed = message { break }
            }
            _ = await served.value
            return heard
        }
        let used = await serve(.init(word: "signer", input: .object([:]), secrets: ["SIGNER_TOKEN": value, "OTHER_TOKEN": "other-0123456789"]))
        guard case .output(let output)? = used.last else { return XCTFail("\(used)") }
        let answer = try JSONDecoder().decode(SignerPackage.Answer.self, from: output.data())
        XCTAssertEqual(answer.names, ["SIGNER_TOKEN"], "the declared secret reached the run, and the other did not")
        XCTAssertEqual(answer.length, value.count)
        XCTAssertNil(answer.other)

        let echoed = await serve(.init(word: "signer", input: .object(["mode": .string("echo")]), model: true, agents: ["echo"],
                                       secrets: ["SIGNER_TOKEN": value]))
        guard case .output(let echo)? = echoed.last else { return XCTFail("\(echoed)") }
        XCTAssertEqual(try JSONDecoder().decode(SignerPackage.Answer.self, from: echo.data()).echoed, "[secret SIGNER_TOKEN]")
        for message in echoed {
            XCTAssertFalse(String(decoding: try message.line(), as: UTF8.self).contains(value), "the agent said the value in `\(message.kind)`")
        }
        XCTAssertTrue(echoed.contains(.note("signing in with [secret SIGNER_TOKEN]")))

        let alone = await serve(.init(word: "signer", input: .object([:])))
        guard case .output(let asked)? = alone.last else { return XCTFail("\(alone)") }
        XCTAssertEqual(try JSONDecoder().decode(SignerPackage.Answer.self, from: asked.data()).interactions, [.secret(SignerPackage.token)],
                       "a host that holds none is asked for it by name")
    }

    func testAFieldAReaderDoesNotKnowIsIgnoredAndAMessageItDoesNotKnowIsNot() throws {
        XCTAssertEqual(try AgentWire.read(Data(#"{"note":"hi","later":true}"#.utf8)), .note("hi"))
        XCTAssertEqual(try AgentWire.read(Data(#"{"hello":{"wire":"granite-agent/1","since":"later"}}"#.utf8)), .hello(.init()))
        XCTAssertThrowsError(try AgentWire.read(Data(#"{"shout":"hi"}"#.utf8)))
    }

    func testAnEntryDescribesAnAgentWithoutItsType() throws {
        let echo = AnyAgentPackage(EchoPackage.self)
        let entry = AgentWire.Entry(.package(echo))
        XCTAssertEqual(entry.kind, .package)
        XCTAssertEqual(entry.word, "echo")
        XCTAssertEqual(entry.module, "GraniteAgentsTests")
        XCTAssertEqual(entry.schema, echo.schema)
        XCTAssertEqual(entry.fields, EchoPackage.fields)
        XCTAssertNil(entry.guide, "an empty guide is left out")
        XCTAssertNil(entry.takes, "a package that reads no file of the person's says nothing of it")
        XCTAssertNil(entry.keeps)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(entry), as: UTF8.self).contains("takes"))
        let read = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(entry))
        XCTAssertEqual(read, entry)
        guard case .package(let described) = read.rosterEntry(perform: { _, _ in Data("\"remote\"".utf8) }) else { return XCTFail() }
        XCTAssertEqual(described.word, "echo")
        XCTAssertTrue(described.takesDirectory, "the schema came along")
        let hosted = AgentWire.Entry(.package(AnyAgentPackage(HostedPackage.self)))
        XCTAssertEqual(hosted.takes, ["public.image"])
        XCTAssertEqual(hosted.keeps, HostedPackage.keeps)
        let hostedRead = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(hosted))
        guard case .package(let hostedDescribed) = hostedRead.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(hostedDescribed.takes, ["public.image"], "what it takes crosses a description")
        XCTAssertEqual(hostedDescribed.keeps, HostedPackage.keeps)
        XCTAssertNil(entry.needs, "a package that needs no agent says nothing of it")
        let needy = AgentWire.Entry(.package(AnyAgentPackage(NeedyPackage.self)))
        XCTAssertEqual(needy.needs, NeedyPackage.needs)
        let needyRead = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(needy))
        guard case .package(let needyDescribed) = needyRead.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(needyDescribed.needs, NeedyPackage.needs, "what it needs crosses a description")
        XCTAssertNil(entry.secrets, "a package that asks for no secret says nothing of it")
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(entry), as: UTF8.self).contains("secrets"))
        let before = try JSONDecoder().decode(AgentWire.Entry.self, from: Data(#"{"kind":"package","word":"echo","summary":"s","module":"M","type":"M.Echo"}"#.utf8))
        guard case .package(let beforeDescribed) = before.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(beforeDescribed.secrets, [], "an entry from before them reads as asking for none")
        let signer = AgentWire.Entry(.package(AnyAgentPackage(SignerPackage.self)))
        XCTAssertEqual(signer.secrets, [SignerPackage.token])
        let signerRead = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(signer))
        guard case .package(let signerDescribed) = signerRead.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(signerDescribed.secrets, [SignerPackage.token], "what it may ask for crosses a description")
        let worker = AgentWire.Entry(.worker(AnyWorkerSpec(ScoutWorker.self)))
        XCTAssertEqual(worker.kind, .worker)
        guard case .worker(let spec) = worker.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(spec.word, "scout")
        XCTAssertNil(spec.opening(word: "scout", project: "p"), "a described worker opens as its host does")
    }

    func testAnEntryWithActionsReadsBackAndOneWithoutReadsAsBefore() throws {
        let slate = AgentWire.Entry(.package(AnyAgentPackage(SlatePackage.self)))
        let read = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(slate))
        XCTAssertEqual(read, slate)
        guard case .package(let described) = read.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(described.actions, SlatePackage.actions, "what each action does crosses a description")
        XCTAssertEqual(described.references, SlatePackage.references)
        XCTAssertEqual(described.output, AnyAgentPackage(SlatePackage.self).output, "the keys it gives, typed, with no type to read them from")
        XCTAssertEqual(AgentActionStatement.line(described), AgentActionStatement.line(AnyAgentPackage(SlatePackage.self)))

        let before = try JSONDecoder().decode(AgentWire.Entry.self, from: Data(#"{"kind":"package","word":"echo","summary":"s","module":"M","type":"M.Echo"}"#.utf8))
        XCTAssertNil(before.actions)
        XCTAssertNil(before.references)
        XCTAssertNil(before.output)
        guard case .package(let old) = before.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(old.actions, [], "an entry from before them declares none")
        XCTAssertEqual(old.references, [])
        XCTAssertEqual(old.output, .object([]))
        let echo = String(decoding: try JSONEncoder().encode(AgentWire.Entry(.package(AnyAgentPackage(EchoPackage.self)))), as: UTF8.self)
        for key in ["\"actions\"", "\"references\"", "\"output\""] { XCTAssertFalse(echo.contains(key), "\(key) is left out when there are none") }
    }

    /// A described agent stands for a runner in any language: its host holds the answer to its actions at the same door.
    func testTheHostHoldsADescribedAgentsAnswerToItsActions() async throws {
        let entry = AgentWire.Entry(.package(AnyAgentPackage(SlatePackage.self)))
        guard case .package(let breaking) = entry.rosterEntry(perform: { _, _ in Data(#"{"action":"deck","deck":{"font":"serif"}}"#.utf8) }),
              case .package(let keeping) = entry.rosterEntry(perform: { _, _ in
                  Data(#"{"action":"deck","deck":{"aspect":1.5,"font":"serif","palette":"tide","slides":10},"paths":[]}"#.utf8) })
        else { return XCTFail() }
        do {
            _ = try await breaking.perform(Data(#"{"action":"deck"}"#.utf8), host: AgentHost(phase: .craft))
            XCTFail("a breaking answer was passed on")
        } catch AgentPackageError.refused(let word, let refusal, _) {
            XCTAssertEqual(word, "slate")
            XCTAssertEqual(refusal, AgentRefusal(.answer, ["`deck.palette` is missing, which slate gives", "`deck.slides` is missing, which slate gives",
                                                           "`deck.aspect` is missing, which slate gives"]))
        }
        let kept = try await keeping.perform(Data(#"{"action":"deck"}"#.utf8), host: AgentHost(phase: .craft))
        XCTAssertEqual(kept, Data(#"{"action":"deck","deck":{"aspect":1.5,"font":"serif","palette":"tide","slides":10},"paths":[]}"#.utf8),
                       "a conforming answer passes byte for byte")
    }
}
