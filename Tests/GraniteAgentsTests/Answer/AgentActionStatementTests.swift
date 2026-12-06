import Foundation
import XCTest
@testable import GraniteAgents

/// What a host shows of an agent's actions, in the agent's own words: the spec line, and the whole declaration where the
/// agent is used. Every word comes from a declared name, effect, phase, key or row.
final class AgentActionStatementTests: XCTestCase {
    private func described(schema: GraniteSchema = .object([]), phases: [AgentPhase] = AgentPhase.allCases, actions: [AgentAction],
                           references: [AgentReference] = [], output: GraniteSchema = .object([])) -> AnyAgentPackage {
        AnyAgentPackage(word: "made", summary: "s", module: "M", type: "M.Made", schema: schema, fields: [:], lanes: nil, guide: "",
                        phases: phases, actions: actions, references: references, output: output, perform: { _, _ in Data() })
    }

    func testTheLineSaysEachActionAndTheTablesItKnows() {
        XCTAssertEqual(AgentActionStatement.line(AnyAgentPackage(SlatePackage.self)),
                       "Actions, by `action` (left out, the phase's default): outline (looks; default in sourcing, strategizing; gives outline); deck (acts; default in craft; gives deck); export(path) (acts; gives pages); check (looks; only as the default in test; gives verdict). Knows themes by name, read from the ask or `theme`, setting deck font, palette: harbor, ledger.")
        // The standard's example: the same agent, with the three actions its input names.
        let slate = AnyAgentPackage(SlatePackage.self)
        let example = described(schema: slate.schema, actions: Array(SlatePackage.actions.prefix(3)), references: SlatePackage.references,
                                output: slate.output)
        XCTAssertEqual(AgentActionStatement.line(example),
                       "Actions, by `action` (left out, the phase's default): outline (looks; default in sourcing, strategizing; gives outline); deck (acts; default in craft; gives deck); export(path) (acts; gives pages). Knows themes by name, read from the ask or `theme`, setting deck font, palette: harbor, ledger.")
    }

    func testActionsThatReadTheSameAreSaidOnce() {
        let field = GraniteSchema.Field(name: "action", schema: .choice(["site", "restyle", "trim", "redo"]), required: false)
        let package = described(schema: .object([field]), actions: [
            .acts("site", gives: ["spec"], defaultIn: [.craft]),
            .acts("trim", required: ["path"], gives: ["spec"], defaultIn: [.craft]),
            .acts("restyle", gives: ["spec"], defaultIn: [.craft]),
            .acts("redo", gives: ["spec"]),
        ], output: .object([GraniteSchema.Field(name: "spec", schema: .string, required: false)]))
        XCTAssertEqual(AgentActionStatement.line(package),
                       "Actions, by `action` (left out, the phase's default): site, restyle (acts; default in craft; gives spec); trim(path) (acts; default in craft; gives spec); redo (acts; gives spec).",
                       "said once where the first is; an action that requires a field is said alone")
        let required = described(schema: .object([GraniteSchema.Field(name: "action", schema: .choice(["a", "b"]), required: true)]),
                                 actions: [.looks("a"), .looks("b", mayGive: ["n"])])
        XCTAssertEqual(AgentActionStatement.line(required), "Actions, by `action`: a (looks); b (looks; gives n?).")
        let chosen = described(schema: .object([GraniteSchema.Field(name: "action", schema: .choice(["a"]), required: false)]), actions: [.looks("a")])
        XCTAssertEqual(AgentActionStatement.line(chosen), "Actions, by `action` (left out, the agent's choice): a (looks).")
    }

    func testAOneActionLine() {
        XCTAssertEqual(AgentActionStatement.line(AnyAgentPackage(TintPackage.self)), "Every call: tint (acts; gives width, height).")
    }

    func testTheSaidFormSaysEveryRowsValues() {
        XCTAssertEqual(AgentActionStatement.said(AnyAgentPackage(SlatePackage.self), named: "slate"), """
        What each `action` does, as slate declares it:
        - outline: looks; default in sourcing, strategizing; gives outline
        - deck: acts; default in craft; knows themes; makes deck; gives deck
        - export: acts; reads path; requires path; makes pdf; gives pages
        - check: looks; only as the default in test; gives verdict
        themes, by name, read from the ask or `theme`: harbor sets deck font serif, palette tide; ledger sets deck font sans, palette ink.
        """)
        XCTAssertEqual(AgentActionStatement.said(AnyAgentPackage(TintPackage.self), named: "tint"), """
        What every call does, as tint declares it:
        - tint: acts; makes image; gives width, height
        """)
        let rows = AgentReference(name: "sizes", by: "name", from: ["size"], rows: [
            .init("small", answers: ["count": .integer(2), "box": .object(["w": .integer(1), "h": .integer(2)])]), .init("none"),
        ])
        let package = described(actions: [.looks("size", reads: [], knows: ["sizes"], gives: ["count", "box"])], references: [rows],
                                output: .object([GraniteSchema.Field(name: "count", schema: .integer, required: false),
                                                 GraniteSchema.Field(name: "box", schema: .object([GraniteSchema.Field(name: "w", schema: .integer, required: true)]), required: false)]))
        XCTAssertEqual(AgentActionStatement.said(package, named: "sizer"), """
        What every call does, as sizer declares it:
        - size: looks; reads no field; knows sizes; gives count, box
        sizes, by name, read from `size`: small sets count 2, box w 1, h 2; none.
        """, "fields in the output's order, then the rest alphabetically; a value not a string is JSON")
        XCTAssertEqual(AgentActionStatement.line(package), "Every call: size (looks; gives count, box). Knows sizes by name, read from `size`, setting count, box w, h: small, none.")
    }

    func testNoActionsSayNothing() {
        XCTAssertEqual(AgentActionStatement.line(AnyAgentPackage(MakerPackage.self)), "")
        XCTAssertEqual(AgentActionStatement.said(AnyAgentPackage(MakerPackage.self), named: "maker"), "")
    }
}
