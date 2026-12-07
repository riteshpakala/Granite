import Foundation
import XCTest
@testable import GraniteAgents

/// Declared actions, as rows: an agent that declares none answers as it did; an entry carries actions, tables and the
/// keys they give; each way an answer breaks its action is refused as `answer` with its sentence, by the runner and by
/// the host, and a null counts as absent; a package of one action is filled with it; a call that leaves out a required
/// field is refused as `input` before it runs; an acting call in a quiet phase still reaches the agent; a bare call is
/// held to its phase's default; and each given value is held to its Output's schema.
final class AgentActionTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("granite-action-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        SlatePackage.ran = false
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private let deck = #""deck": {"font": "serif", "palette": "tide", "slides": 10, "aspect": 1.5}"#

    /// A call of the linked slate, answered as an object.
    private func slate(_ input: String, in phase: AgentPhase?) async throws -> [String: AgentJSON] {
        let data = try await AnyAgentPackage(SlatePackage.self).perform(Data(input.utf8), host: AgentHost(directory: folder.path, phase: phase))
        guard case .object(let object)? = AgentJSON(data: data) else { XCTFail("not an object"); return [:] }
        return object
    }

    /// Slate as its host knows it, from its entry alone, answering `answer`: a runner in any language.
    private func described(_ answer: String, _ package: AnyAgentPackage = AnyAgentPackage(SlatePackage.self)) -> AnyAgentPackage {
        guard case .package(let described) = AgentWire.Entry(.package(package)).rosterEntry(perform: { _, _ in Data(answer.utf8) })
        else { fatalError("a package's entry describes a package") }
        return described
    }

    /// What `call` was refused with; nil when it answered.
    private func refusal(_ call: () async throws -> Data) async -> (refusal: AgentRefusal, said: String)? {
        do {
            _ = try await call()
            return nil
        } catch AgentPackageError.refused(_, let refusal, let said) {
            return (refusal, said)
        } catch {
            XCTFail("not a refusal: \(error)")
            return nil
        }
    }

    func testAnAgentThatDeclaresNoActionsAnswersAsItDid() async throws {
        let entry = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(AgentWire.Entry(.package(AnyAgentPackage(MakerPackage.self)))))
                                  as? [String: Any])
        for key in ["actions", "references", "output"] { XCTAssertNil(entry[key], "an agent that declares no actions has the entry it had") }
        XCTAssertEqual(AnyAgentPackage(MakerPackage.self).output, .object([]))

        let input = #"{"name": "ada", "directory": "\#(folder.path)"}"#
        let made = try await AnyAgentPackage(MakerPackage.self).perform(Data(input.utf8), host: AgentHost(directory: folder.path))
        guard case .object(let answer)? = AgentJSON(data: made) else { return XCTFail() }
        XCTAssertEqual(answer["card"], .string("ada"))
        XCTAssertNil(answer["action"])

        // An old answer, an `action` of any shape in it, passes byte for byte for an agent that declares nothing.
        let old = #"{"action": 7,  "paths": [], "said": "hi"}"#
        let plain = AnyAgentPackage(word: "plain", summary: "s", module: "M", type: "M.Plain", schema: .object([]), fields: [:], lanes: nil,
                                    guide: "", perform: { _, _ in Data(old.utf8) })
        let passed = try await plain.perform(Data("{}".utf8))
        XCTAssertEqual(passed, Data(old.utf8))
    }

    func testAnEntryCarriesItsActionsTablesAndTheKeysTheyGive() throws {
        let entry = AgentWire.Entry(.package(AnyAgentPackage(SlatePackage.self)))
        XCTAssertEqual(entry.actions, SlatePackage.actions)
        XCTAssertEqual(entry.references, [SlatePackage.themes])
        XCTAssertEqual(entry.output?.fields.map(\.name), ["outline", "deck", "pages", "verdict"],
                       "the Output's keys some action gives, in decoding order, and no other")
        XCTAssertEqual(entry.output?.fields.first { $0.name == "deck" }?.schema.fields.map(\.name), ["font", "palette", "slides", "aspect", "title"])
        let read = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(entry))
        XCTAssertEqual(read, entry)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func json<T: Encodable>(_ value: T) throws -> String { String(decoding: try encoder.encode(value), as: UTF8.self) }
        XCTAssertEqual(try json(SlatePackage.actions[0]), #"{"defaultIn":["sourcing","strategizing"],"effect":"looks","gives":["outline"],"name":"outline"}"#,
                       "empty lists and a nil `reads` are left out")
        XCTAssertEqual(try json(SlatePackage.actions[2]), #"{"effect":"acts","gives":["pages"],"makes":["pdf"],"name":"export","reads":["path"],"required":["path"]}"#)
        let readsNothing = AgentAction.looks("count", reads: [])
        XCTAssertEqual(try json(readsNothing), #"{"effect":"looks","name":"count","reads":[]}"#, "`reads: []` reads no field, and is kept")
        XCTAssertEqual(try JSONDecoder().decode(AgentAction.self, from: Data(#"{"name":"count","effect":"looks"}"#.utf8)), AgentAction.looks("count"))
        XCTAssertEqual(try json(SlatePackage.themes.rows[0]), #"{"answers":{"deck":{"font":"serif","palette":"tide"}},"key":"harbor"}"#,
                       "a row is the agent's own table row, encoded")

        struct Nulls: Encodable {
            enum Keys: String, CodingKey { case gone, kept }
            func encode(to encoder: Encoder) throws {
                var keyed = encoder.container(keyedBy: Keys.self)
                try keyed.encodeNil(forKey: .gone)
                try keyed.encode(1, forKey: .kept)
            }
        }
        XCTAssertEqual(AgentReference.Row("k", answers: "top", Nulls()).answers, ["top": .object(["kept": .integer(1)])], "a row leaves its nulls out")
        XCTAssertEqual(AgentReference.Row("k", answers: "top", Double.nan).answers, [:], "a value that does not encode answers nothing")
        XCTAssertEqual(AgentAction.acts("tint", defaultIn: [.test, .craft]).defaultIn, [.craft, .test])
        XCTAssertEqual(AgentAction.acts("tint").available(among: AgentPhase.allCases), [.craft, .test, .writing])
        XCTAssertEqual(AgentAction.acts("trace", defaultIn: [.writing]).available(among: [.writing]), [.writing], "an action that makes a stand-in")
        XCTAssertEqual(AgentAction.looks("peek").available(among: [.test, .sourcing]), [.sourcing, .test])
        XCTAssertEqual(AgentEffect.allCases.filter(\.changes), [.acts])
    }

    func testEachWayAnAnswerBreaksItsActionIsRefusedAsAnAnswer() async throws {
        let resolved = AgentAnswerCheck.resolved("notes.md", under: folder.path)
        let rows: [(input: String, phase: AgentPhase?, answer: String, reason: String)] = [
            ("{}", nil, #"{"paths": [], "outline": []}"#,
             "`action` is missing: slate declares `outline`, `deck`, `export`, `check`, and an answer names the one it did"),
            ("{}", nil, #"{"action": 3, "outline": []}"#, "`action` is not a string: it names the one of slate's actions the call did"),
            ("{}", nil, #"{"action": "present"}"#, "`action` is `present`, which is not one of slate's actions: `outline`, `deck`, `export`, `check`"),
            (#"{"action": "outline"}"#, .craft, #"{"action": "check", "verdict": "fine"}"#, "`action` is `check`, and the call asked for `outline`"),
            ("{}", .sourcing, #"{"action": "check", "verdict": "fine"}"#,
             "`action` is `check`, and a call that names no action, made in `sourcing`, does `outline`"),
            (#"{"action": "deck"}"#, .strategizing, #"{"action": "deck", \#(deck)}"#,
             "`action` is `deck`, which acts, and the call was made in `strategizing`, where a call to slate changes nothing"),
            (#"{"action": "deck"}"#, .craft, #"{"action": "deck", "deck": null}"#, "`deck` gives `deck`, and the answer carries none"),
            (#"{"action": "deck"}"#, .craft, #"{"action": "deck", \#(deck), "verdict": "fine"}"#, "`verdict` is not a key `deck` gives: it gives `deck`"),
            (#"{"action": "deck"}"#, .craft, #"{"action": "deck", "deck": {"font": "comic", "palette": "tide", "slides": 10, "aspect": 1.5}}"#,
             "`deck.font` is `comic`, where slate gives one of `serif`, `sans`"),
            (#"{"action": "outline"}"#, .craft, #"{"action": "outline", "outline": [], "paths": ["notes.md"]}"#,
             "`paths` names \(resolved), in the host's folder: `outline` looks, and a call for it changes nothing"),
            (#"{"action": "outline"}"#, .craft, #"{"action": "outline", "outline": [], "made": [{"kind": "deck", "name": "a", "state": "unchanged"}, {"kind": "deck", "name": "b"}]}"#,
             "`made[1]` was written, and `outline` looks: a call for it makes nothing"),
            (#"{"action": "outline"}"#, .craft, #"{"action": "outline", "outline": [], "made": [{"kind": "deck", "name": "a", "state": "unchanged"}]}"#,
             "`made[0]` is a `deck`, and `outline` makes nothing"),
            (#"{"action": "deck"}"#, .craft, #"{"action": "deck", \#(deck), "made": [{"kind": "pdf", "name": "a", "state": "unchanged"}]}"#,
             "`made[0]` is a `pdf`, and `deck` makes `deck`"),
            (#"{"action": "deck"}"#, .craft, #"{"action": "deck", \#(deck), "expected": [{"kind": "pdf", "name": "a"}]}"#,
             "`expected[0]` is a `pdf`, and `deck` makes `deck`"),
        ]
        for row in rows {
            let said = await refusal { try await described(row.answer).perform(Data(row.input.utf8), host: AgentHost(directory: folder.path, phase: row.phase)) }
            let found = try XCTUnwrap(said, "answered: \(row.answer)")
            XCTAssertEqual(found.refusal.kind, .answer, row.reason)
            XCTAssertTrue(found.refusal.reasons.contains(row.reason), "\(row.reason)\n  said: \(found.refusal.reasons)")
            XCTAssertTrue(found.said.hasPrefix("slate's answer breaks its declared actions"), found.said)
        }

        // An action that gives no key of its own, and the defaults of a phase said with `or`.
        let quiet = AnyAgentPackage(word: "plain", summary: "s", module: "M", type: "M.Plain", schema: .object([]), fields: [:], lanes: nil, guide: "",
                                    phases: AgentPhase.allCases,
                                    actions: [.looks("ping", defaultIn: [.test]), .looks("peek", defaultIn: [.test]), .looks("poke", defaultIn: [.test]),
                                              .looks("pull")],
                                    perform: { _, _ in Data() })
        let pinged = await refusal { try await self.described(#"{"action": "ping", "stray": 1}"#, quiet).perform(Data("{}".utf8)) }
        XCTAssertEqual(pinged?.refusal.reasons, ["`stray` is not a key `ping` gives: it gives no key of its own"])
        let pulled = await refusal { try await self.described(#"{"action": "pull"}"#, quiet).perform(Data("{}".utf8), host: AgentHost(phase: .test)) }
        XCTAssertEqual(pulled?.refusal.reasons, ["`action` is `pull`, and a call that names no action, made in `test`, does `ping`, `peek` or `poke`"])

        // A null counts as absent: another action's key, null as a runner in another language or a hand-written
        // `encode` writes a nil optional, passes byte for byte.
        let nulled = #"{"action": "deck", \#(deck), "verdict": null, "paths": []}"#
        let passedNull = try await described(nulled).perform(Data(#"{"action": "deck"}"#.utf8), host: AgentHost(directory: folder.path, phase: .craft))
        XCTAssertEqual(passedNull, Data(nulled.utf8), "a null own key of another action is no key")

        let notAnObject = await refusal { try await self.described("[1]").perform(Data("{}".utf8)) }
        XCTAssertEqual(notAnObject?.refusal, AgentRefusal(.answer, "slate answered something that is not an object"))

        // The runner holds its own answer the same way, linked.
        let runnerRows: [(mode: String, reason: String)] = [
            ("unsaid", "`action` is missing: slate declares `outline`, `deck`, `export`, `check`, and an answer names the one it did"),
            ("extra", "`verdict` is not a key `outline` gives: it gives `outline`"),
            ("short", "`outline` gives `outline`, and the answer carries none"),
        ]
        for row in runnerRows {
            let said = await refusal { try await AnyAgentPackage(SlatePackage.self).perform(Data(#"{"mode": "\#(row.mode)"}"#.utf8),
                                                                                          host: AgentHost(directory: self.folder.path, phase: .sourcing)) }
            XCTAssertEqual(said?.refusal.kind, .answer, row.mode)
            XCTAssertTrue(said?.refusal.reasons.contains(row.reason) == true, "\(row.mode): \(String(describing: said?.refusal.reasons))")
        }
    }

    func testAOneActionAgentIsFilledWithItsAction() async throws {
        let data = try await AnyAgentPackage(TintPackage.self).perform(Data("{}".utf8), host: AgentHost(directory: folder.path))
        guard case .object(let answer)? = AgentJSON(data: data) else { return XCTFail() }
        XCTAssertEqual(answer["action"], .string("tint"))
        XCTAssertEqual(answer["width"], .integer(4))
        XCTAssertEqual(answer["format"], .string(AgentAnswerStandard.format), "checked and stamped as before")

        let unsaid = #"{"agent":{"word":"tint"},"format":"granite-answer/1","height":3,"paths":[],"width":4}"#
        let filled = try await described(unsaid, AnyAgentPackage(TintPackage.self)).perform(Data("{}".utf8))
        guard case .object(var expected)? = AgentJSON(data: Data(unsaid.utf8)) else { return XCTFail() }
        expected["action"] = .string("tint")
        XCTAssertEqual(filled, AgentJSON.object(expected).data(), "the fill is the one change")

        let nulled = #"{"action": null, "height": 3, "paths": [], "width": 4}"#
        let filledNull = try await described(nulled, AnyAgentPackage(TintPackage.self)).perform(Data("{}".utf8))
        guard case .object(let filledAnswer)? = AgentJSON(data: filledNull) else { return XCTFail() }
        XCTAssertEqual(filledAnswer["action"], .string("tint"), "a null `action` says none, and is filled")

        let said = #"{"action": "tint",  "height": 3, "paths": [], "width": 4}"#
        let passed = try await described(said, AnyAgentPackage(TintPackage.self)).perform(Data("{}".utf8))
        XCTAssertEqual(passed, Data(said.utf8), "an answer that says its action passes byte for byte")
    }

    func testACallThatLeavesOutAnActionsRequiredFieldIsRefusedAsInputBeforeItRuns() async throws {
        for input in [#"{"action": "export"}"#, #"{"action": "export", "path": null}"#] {
            let said = await refusal { try await AnyAgentPackage(SlatePackage.self).perform(Data(input.utf8), host: AgentHost(directory: self.folder.path)) }
            XCTAssertEqual(said?.refusal, AgentRefusal(.input, "`export` requires `path`: the call left it out"), input)
            XCTAssertFalse(SlatePackage.ran, "nothing ran")
        }
        let held = await refusal { try await self.described("{}").perform(Data(#"{"action": "export"}"#.utf8)) }
        XCTAssertEqual(held?.refusal.kind, .input, "the host refuses it too, before any runner is spawned")

        let exported = try await slate(#"{"action": "export", "path": "exports/talk.pdf"}"#, in: .craft)
        XCTAssertEqual(exported["pages"], .integer(12))
        XCTAssertTrue(SlatePackage.ran)
    }

    func testAnActingCallInAQuietPhaseReachesTheAgent() async throws {
        let said = await refusal { try await AnyAgentPackage(SlatePackage.self).perform(Data(#"{"action": "deck"}"#.utf8),
                                                                                      host: AgentHost(directory: self.folder.path, phase: .strategizing)) }
        XCTAssertEqual(said?.refusal.kind, .call, "the agent refuses it itself: Granite holds no call for its phase")
        XCTAssertTrue(said?.refusal.reasons.first?.contains("call it in craft") == true, "\(String(describing: said))")
        XCTAssertTrue(SlatePackage.ran, "the call reached the run")
    }

    func testABareCallIsHeldToItsPhasesDefault() async throws {
        let astray = await refusal { try await AnyAgentPackage(SlatePackage.self).perform(Data(#"{"mode": "astray"}"#.utf8),
                                                                                        host: AgentHost(directory: self.folder.path, phase: .sourcing)) }
        XCTAssertEqual(astray?.refusal.kind, .answer)
        XCTAssertTrue(astray?.refusal.reasons.contains("`action` is `deck`, and a call that names no action, made in `sourcing`, does `outline`") == true,
                      "\(String(describing: astray?.refusal.reasons))")

        let expected: [(AgentPhase, String, String)] = [(.sourcing, "outline", "outline"), (.strategizing, "outline", "outline"),
                                                        (.craft, "deck", "deck"), (.test, "check", "verdict")]
        for (phase, action, key) in expected {
            let answer = try await slate("{}", in: phase)
            XCTAssertEqual(answer["action"], .string(action), phase.rawValue)
            XCTAssertNotNil(answer[key], phase.rawValue)
        }
        let themed = try await slate(#"{"theme": "ledger"}"#, in: .craft)
        XCTAssertEqual(themed["deck"], .object(["font": .string("sans"), "palette": .string("ink"), "slides": .integer(10), "aspect": .number(1.5)]))
    }

    func testAValueIsHeldToTheOutputsSchema() async throws {
        func deck(_ value: String) async -> AgentRefusal? {
            await refusal { try await self.described(#"{"action": "deck", "deck": \#(value)}"#).perform(Data(#"{"action": "deck"}"#.utf8)) }?.refusal
        }
        let refused: [(String, String)] = [
            (#"{"font": "comic", "palette": "tide", "slides": 10, "aspect": 1.5}"#, "`deck.font` is `comic`, where slate gives one of `serif`, `sans`"),
            (#"{"font": "serif", "palette": "tide", "slides": "ten", "aspect": 1.5}"#, "`deck.slides` is a string, where slate gives an integer"),
            (#"{"font": "serif", "slides": 10, "aspect": 1.5}"#, "`deck.palette` is missing, which slate gives"),
            (#""a deck""#, "`deck` is a string, where slate gives an object"),
        ]
        for (value, reason) in refused {
            let said = await deck(value)
            XCTAssertEqual(said, AgentRefusal(.answer, reason), value)
        }
        let passed = [
            #"{"font": "serif", "palette": "tide", "slides": 10, "aspect": 1.5, "shade": "blue"}"#,
            #"{"font": "serif", "palette": "tide", "slides": 10, "aspect": 1.5, "title": null}"#,
            #"{"font": "serif", "palette": "tide", "slides": 10, "aspect": 2}"#,
        ]
        for value in passed {
            let said = await deck(value)
            XCTAssertNil(said, "\(value): a nested unknown key, an optional null and an integer for a number all pass")
        }
    }
}
