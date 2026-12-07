import Foundation
import XCTest
@testable import GraniteAgents

/// Where an agent is available and what it requires, as rows: the list a package says and the one it is given when
/// it says none; the entry that carries both, and leaves both out for an agent that says neither; the phase a host
/// hands a run; and the promise of a phase that changes nothing, held to the files an answer names.
final class AgentPhaseTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("granite-phase-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("work"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private var work: String { folder.appendingPathComponent("work").path }
    private var support: String { folder.appendingPathComponent("support/Looker").path }

    private func look(_ write: String?, in phase: AgentPhase?) async throws -> LookerPackage.Answer {
        let input = write.map { #"{"write": "\#($0)"}"# } ?? "{}"
        let host = AgentHost(directory: work, phase: phase, support: support)
        let data = try await AnyAgentPackage(LookerPackage.self).perform(Data(input.utf8), host: host)
        return try JSONDecoder().decode(LookerPackage.Answer.self, from: data)
    }

    func testAnAgentListsItsPhasesAndOneThatListsNoneWorksAndIsChecked() {
        XCTAssertEqual(AnyAgentPackage(LookerPackage.self).phases, [.sourcing, .strategizing, .craft, .test],
                       "each once, in the order of a host's work, however the package wrote them")
        XCTAssertEqual(AnyAgentPackage(LookerPackage.self).requires, [.internet])
        XCTAssertEqual(AnyAgentPackage(EchoPackage.self).phases, [.craft, .test], "an agent that lists none is where agents always ran")
        XCTAssertEqual(AnyAgentPackage(EchoPackage.self).requires, [])
        XCTAssertEqual(AgentPhase.statement([.test, .sourcing]), "sourcing, test")
        XCTAssertEqual(AgentPhase.statement([]), "no phase")
        XCTAssertEqual(AgentPhase.allCases.filter(\.changes), [.craft, .test, .writing], "sourcing and strategizing change nothing")
        XCTAssertEqual(AgentPhase.statement([.writing, .sourcing]), "sourcing, writing", "writing comes after a run's four")
        XCTAssertFalse(AgentPhase.unlisted.contains(.writing), "an agent that lists nothing is not brought into a manuscript")
        XCTAssertEqual(AgentRequirement.internet.said, "the internet")
    }

    func testAnEntrySaysBothOnlyWhenTheAgentDoes() throws {
        let plain = AgentWire.Entry(.package(AnyAgentPackage(EchoPackage.self)))
        XCTAssertNil(plain.phases)
        XCTAssertNil(plain.requires)
        let line = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        XCTAssertFalse(line.contains("phases") || line.contains("requires"), "an agent that says neither is the entry it always was")

        let looker = AgentWire.Entry(.package(AnyAgentPackage(LookerPackage.self)))
        XCTAssertEqual(looker.phases, [.sourcing, .strategizing, .craft, .test])
        XCTAssertEqual(looker.requires, [.internet])
        let read = try JSONDecoder().decode(AgentWire.Entry.self, from: try JSONEncoder().encode(looker))
        XCTAssertEqual(read, looker)
        guard case .package(let described) = read.rosterEntry(perform: { _, _ in Data() }) else { return XCTFail() }
        XCTAssertEqual(described.phases, [.sourcing, .strategizing, .craft, .test], "where it is available crosses a description")
        XCTAssertEqual(described.requires, [.internet])
    }

    func testAnEntryFromBeforeThemReadsAsCraftAndTestAndAnEmptyListAsNoPhase() throws {
        let before = #"{"kind": "package", "word": "old", "summary": "s", "module": "M", "type": "M.Old"}"#
        guard case .package(let old) = try JSONDecoder().decode(AgentWire.Entry.self, from: Data(before.utf8)).rosterEntry(perform: { _, _ in Data() })
        else { return XCTFail() }
        XCTAssertEqual(old.phases, [.craft, .test])
        XCTAssertEqual(old.requires, [])
        let named = #"{"kind": "package", "word": "named", "summary": "s", "module": "M", "type": "M.Named", "phases": [], "requires": ["internet", "a-gpu"]}"#
        guard case .package(let only) = try JSONDecoder().decode(AgentWire.Entry.self, from: Data(named.utf8)).rosterEntry(perform: { _, _ in Data() })
        else { return XCTFail() }
        XCTAssertEqual(only.phases, [], "an empty list: only on a person's word")
        XCTAssertEqual(only.requires, [.internet, AgentRequirement(rawValue: "a-gpu")], "a requirement a host does not know still reads")
    }

    func testARunReadsThePhaseItsCallWasMadeIn() async throws {
        for phase in AgentPhase.allCases {
            let answer = try await look(nil, in: phase)
            XCTAssertEqual(answer.phase, phase.rawValue)
        }
        let alone = try await look(nil, in: nil)
        XCTAssertNil(alone.phase, "a host with no phases says none, and the run does as asked")
        XCTAssertNil(AgentHost.none.phase)
        XCTAssertEqual(AgentHost(phase: .test).serving(nil).phase, .test, "the phase stays when the agents offered change")
    }

    func testACallMadeWhereNothingChangesWritesNothingIntoTheHostsFolder() async throws {
        for phase in [AgentPhase.sourcing, .strategizing] {
            do {
                _ = try await look("folder", in: phase)
                XCTFail("a file written into the host's folder while \(phase.rawValue) was answered")
            } catch AgentPackageError.refused(let word, let refusal, _) {
                XCTAssertEqual(word, "looker")
                XCTAssertEqual(refusal.kind, .answer)
                XCTAssertTrue(refusal.reasons.contains { $0.contains("lists `\(phase.rawValue)`, and a call made there changes nothing") }, "\(refusal.reasons)")
            }
            let kept = try await look("support", in: phase)
            XCTAssertEqual(kept.paths.count, 1, "what it keeps in its own folder is not the host's work")
        }
        for phase in [AgentPhase.craft, .test, .writing] {
            let made = try await look("folder", in: phase)
            XCTAssertEqual(made.paths.count, 1, "\(phase.rawValue) may make things")
        }
        let asked = try await look("folder", in: nil)
        XCTAssertEqual(asked.paths.count, 1, "a host with no phases holds it to none")
    }

    func testAnAgentThatDidNotListThePhaseMadeNoPromise() async throws {
        // A host may call an agent anywhere on a person's word; one that lists only craft and test is not held to
        // a promise it never made.
        let input = #"{"name": "ada", "directory": "\#(work)"}"#
        let data = try await AnyAgentPackage(MakerPackage.self).perform(Data(input.utf8), host: AgentHost(directory: work, phase: .sourcing))
        guard case .object(let answer)? = AgentJSON(data: data) else { return XCTFail() }
        XCTAssertEqual(answer["card"], .string("ada"))
    }
}
