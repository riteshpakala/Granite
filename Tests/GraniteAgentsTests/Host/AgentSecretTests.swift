import Foundation
import XCTest
@testable import GraniteAgents

/// The secrets a host holds for an agent: a run reads the ones its package declares and no other, asks for a missing one
/// by name, and whatever it says back (its answer, a note, an ask of the model, a call of another agent, a failure) has
/// the value withheld. A sign-in and a secret are interactions the runner's check holds to their shapes.
@MainActor
final class AgentSecretTests: XCTestCase {
    private let value = "tok-0123456789abcdef"

    private func call(_ mode: String? = nil, host: AgentHost) async throws -> (answer: SignerPackage.Answer, data: Data) {
        let input = mode.map { #"{"mode": "\#($0)"}"# } ?? "{}"
        let data = try await AnyAgentPackage(SignerPackage.self).perform(Data(input.utf8), host: host)
        return (try JSONDecoder().decode(SignerPackage.Answer.self, from: data), data)
    }

    func testARunReadsTheSecretsItsPackageDeclaresAndNoOther() async throws {
        let host = AgentHost(secrets: ["SIGNER_TOKEN": value, "OTHER_TOKEN": "other-0123456789"])
        XCTAssertEqual(host.secrets, ["OTHER_TOKEN", "SIGNER_TOKEN"], "the host says the names it holds")
        XCTAssertEqual(host.secret("SIGNER_TOKEN"), value)
        let (answer, _) = try await call(host: host)
        XCTAssertEqual(answer.names, ["SIGNER_TOKEN"], "the run sees only what its package declares")
        XCTAssertEqual(answer.length, value.count, "and reads its value")
        XCTAssertNil(answer.other, "a secret the package does not declare never reaches the run")
        XCTAssertEqual(answer.interactions, [], "holding it, the run asks for nothing")
        XCTAssertEqual(AnyAgentPackage(SignerPackage.self).secrets, [SignerPackage.token])
        XCTAssertEqual(AnyAgentPackage(EchoPackage.self).secrets, [], "a package that declares none asks for none")
    }

    func testWithoutTheSecretTheAnswerAsksForItByName() async throws {
        let (answer, data) = try await call(host: .none)
        XCTAssertEqual(answer.names, [])
        XCTAssertNil(answer.length)
        XCTAssertEqual(answer.interactions, [.secret(SignerPackage.token)])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let asked = try XCTUnwrap((object["interactions"] as? [[String: Any]])?.first)
        XCTAssertEqual(asked.keys.sorted(), ["kind", "name", "url", "why"], "a name, what it is for and where to make one: no value, no paths")
        XCTAssertEqual(asked["kind"] as? String, "secret")
        XCTAssertEqual(asked["name"] as? String, "SIGNER_TOKEN")
        XCTAssertEqual(object["format"] as? String, AgentAnswerStandard.format, "checked and stamped")
    }

    func testWhateverTheRunSaysBackHasTheValueWithheld() async throws {
        let notes = NoteBox()
        let model = FakeHostModel(answer: "ok")
        let inputs = NoteBox()
        let agents = TableAgents(["echo": { data in inputs.append(String(decoding: data, as: UTF8.self)); return data }])
        let host = AgentHost(model: model, agents: agents, secrets: ["SIGNER_TOKEN": value], note: { notes.append($0) })
        let (answer, data) = try await call("echo", host: host)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(value), "nothing of the value is in the encoded answer")
        XCTAssertEqual(answer.echoed, "[secret SIGNER_TOKEN]")
        XCTAssertEqual(answer.notes, ["signed in with [secret SIGNER_TOKEN]"])
        XCTAssertEqual(answer.length, value.count, "the run had the value to use")
        XCTAssertEqual(notes.lines, ["signing in with [secret SIGNER_TOKEN]"], "nor in a note")
        XCTAssertEqual(model.asked.map(\.user), ["the token is [secret SIGNER_TOKEN]"], "nor in an ask of the model")
        XCTAssertEqual(answer.modelSaid, "ok")
        XCTAssertEqual(inputs.lines, [#"{"text":"[secret SIGNER_TOKEN]"}"#], "nor in a call of another agent")
    }

    func testAFailureThatSaysTheValueIsWithheld() async throws {
        let host = AgentHost(secrets: ["SIGNER_TOKEN": value])
        do {
            _ = try await call("refuse", host: host)
            XCTFail("it was told to refuse")
        } catch AgentPackageError.refused(let word, let refusal, let said) {
            XCTAssertEqual(word, "signer")
            XCTAssertEqual(refusal, AgentRefusal(.call, "the token [secret SIGNER_TOKEN] was refused: make a new one"), "a refusal stays one, of its kind")
            XCTAssertFalse(said.contains(value), said)
        }
        do {
            _ = try await call("fault", host: host)
            XCTFail("it was told to fail")
        } catch {
            XCTAssertEqual("\(error)", "the CLI said: bad token [secret SIGNER_TOKEN]")
            XCTAssertNil(AgentRefusal.of(error), "a fault stays a fault")
        }
        let untouched = SignerPackage.Broke(description: "said nothing")
        XCTAssertEqual("\(AnyAgentPackage.withheld(untouched, held: ["SIGNER_TOKEN": value], word: "signer"))", "said nothing",
                       "an error that said no value is as it was")
        XCTAssertTrue(AnyAgentPackage.withheld(untouched, held: ["SIGNER_TOKEN": value], word: "signer") is SignerPackage.Broke)
    }

    func testASigninAsksTheClientToOpenAPageAndEnterACode() async throws {
        let (answer, data) = try await call("signin", host: .none)
        XCTAssertEqual(answer.interactions, [.signin(url: "https://example.com/device", code: "WDJB-MJHT", title: "Sign in to Example")])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let asked = try XCTUnwrap((object["interactions"] as? [[String: Any]])?.first)
        XCTAssertEqual(asked.keys.sorted(), ["code", "kind", "title", "url"], "about no file, so no paths")
    }

    func testAnAnswerThatAsksForASecretItDoesNotDeclareIsRefused() async throws {
        do {
            _ = try await call("undeclared", host: .none)
            XCTFail("it asked for a secret it does not declare")
        } catch AgentPackageError.refused(_, let refusal, _) {
            XCTAssertEqual(refusal.kind, .answer)
            XCTAssertEqual(refusal.reasons, ["`interactions[0]` asks for the secret `OTHER_TOKEN`, and signer declares `SIGNER_TOKEN`"])
        }
    }

    func testEachWayASigninOrASecretBreaksTheStandard() {
        func one(_ object: [String: AgentJSON], secrets: [AgentSecret] = [SignerPackage.token]) -> [String] {
            AgentAnswerCheck.problems(in: ["paths": .array([]), "interactions": .array([.object(object)])], word: "signer", makes: [],
                                      directory: "/p", secrets: secrets)
        }
        let rows: [(problems: [String], reason: String)] = [
            (one(["kind": .string("secret"), "name": .string("SIGNER_TOKEN"), "value": .string(value)]),
             "`interactions[0]` asks for a secret and carries `value`: it names the secret, never holds its value"),
            (one(["kind": .string("secret")]), "`interactions[0]` asks for a secret: it names it in `name`"),
            (one(["kind": .string("secret"), "name": .string("SIGNER_TOKEN")], secrets: []),
             "`interactions[0]` asks for the secret `SIGNER_TOKEN`, and signer declares none (`secrets`)"),
            (one(["kind": .string("secret"), "name": .string("SIGNER_TOKEN"), "keep": .string("Forever")]),
             "`interactions[0].keep` is one lowercase word: `stored` or `once`"),
            (one(["kind": .string("signin"), "code": .string("WDJB-MJHT")]), "`interactions[0]` is a sign-in: it names the `url` to open"),
            (one(["kind": .string("signin"), "url": .string("javascript:alert(1)")]),
             "`interactions[0].url` is a web page: an http or https address"),
            (one(["kind": .string("signin"), "url": .string("https://example.com/device"), "code": .integer(4)]),
             "`interactions[0].code` is a string"),
            (one(["kind": .string("signin"), "url": .string("https://example.com/device"), "paths": .string("a.png")]),
             "`interactions[0].paths` is a list of paths"),
            (one(["paths": .array([])]), "`interactions[0]` needs a `kind`"),
        ]
        for row in rows { XCTAssertTrue(row.problems.contains(row.reason), "\(row.reason): \(row.problems)") }
        for row in rows { XCTAssertFalse(row.problems.joined().contains(value), "a problem never says the value it found") }
        XCTAssertEqual(one(["kind": .string("secret"), "name": .string("SIGNER_TOKEN"), "why": .string("signs in"),
                            "url": .string("https://example.com/settings/tokens"), "keep": .string("once"), "title": .string("Token")]), [])
        XCTAssertEqual(one(["kind": .string("signin"), "url": .string("https://example.com/device"), "code": .string("WDJB-MJHT")]), [])
        XCTAssertEqual(one(["kind": .string("signin"), "url": .string("http://localhost:3000/callback")]), [], "a web flow with no code")
        XCTAssertEqual(one(["kind": .string("hologram")]), [], "a kind no client knows yet need not name a file")
    }

    func testSecretsAreSaidByTheirNamesAlone() {
        let held: AgentHostSecrets = ["SIGNER_TOKEN": value, "SHORT": "tok-0123", "EMPTY": ""]
        XCTAssertEqual(held.names, ["SHORT", "SIGNER_TOKEN"], "an empty value is no secret")
        XCTAssertEqual("\(held)", "secrets SHORT, SIGNER_TOKEN")
        XCTAssertEqual(String(reflecting: held), "secrets SHORT, SIGNER_TOKEN")
        var dumped = ""
        dump(AgentHost(ask: "sign in", secrets: held), to: &dumped)
        XCTAssertFalse(dumped.contains(value), dumped)
        XCTAssertFalse("\(AgentWire.Perform(word: "signer", input: .object([:]), secrets: held))".contains(value))
        XCTAssertEqual(held.withheld("\(value) and tok-0123"), "[secret SIGNER_TOKEN] and [secret SHORT]",
                       "the longest first, so a value inside another is not split")
        XCTAssertEqual(held.withheld(Data(#"{"said": "a/\#(value)", "\#(value)": 1, "n": 2}"#.utf8)),
                       AgentJSON.object(["said": .string("a/[secret SIGNER_TOKEN]"), "[secret SIGNER_TOKEN]": .integer(1), "n": .integer(2)]).data())
        let plain = Data(#"{"n": 2}"#.utf8)
        XCTAssertEqual(held.withheld(plain), plain, "the same bytes when it says none")
        XCTAssertEqual(held.only(["SHORT", "NONE"]).names, ["SHORT"])
    }
}
