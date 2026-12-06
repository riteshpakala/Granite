import Foundation
import XCTest
@testable import GraniteAgents

/// The declaration's rules, as rows: a well-declared package has no problems, and each way a declaration breaks is said
/// in its own sentence, from the entry alone or, for the two rules only a linked type can show, from the type.
final class AgentActionCheckTests: XCTestCase {
    /// A package that declares an action, and whose Output is not an answer.
    struct Sized: GraniteAgentPackage {
        struct Input: Codable, Sendable { var name: String? }
        struct Size: Codable, Sendable { var size: Int }
        typealias Event = Size
        typealias Output = Size
        typealias Compute = Void
        static let word = "sized"
        static let summary = "says a size."
        static let actions: [AgentAction] = [.looks("size", gives: ["size"])]
        func run(_ input: Input, context: Context) -> AsyncThrowingStream<Size, Error> { AsyncThrowingStream { $0.finish() } }
    }

    /// A colour that must parse, so a walk cannot make one from nothing.
    struct Colour: Codable, Sendable {
        var hex: String
        init(from decoder: Decoder) throws {
            hex = try decoder.singleValueContainer().decode(String.self)
            guard hex.hasPrefix("#") else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a colour")) }
        }
    }

    /// A package whose given key's walk stops at a colour.
    struct Swatched: GraniteAgentPackage {
        struct Input: Codable, Sendable { var name: String? }
        struct Swatch: Codable, Sendable { var colour: Colour; var name: String }
        struct Answer: AgentAnswer { var paths: [String]; var swatch: Swatch? }
        typealias Event = Answer
        typealias Output = Answer
        typealias Compute = Void
        static let word = "swatched"
        static let summary = "says a swatch."
        static let actions: [AgentAction] = [.looks("swatch", gives: ["swatch"])]
        func run(_ input: Input, context: Context) -> AsyncThrowingStream<Answer, Error> { AsyncThrowingStream { $0.finish() } }
    }

    private let base = AgentWire.Entry(.package(AnyAgentPackage(SlatePackage.self)))

    private func field(_ name: String, _ schema: GraniteSchema, _ required: Bool = false) -> GraniteSchema.Field {
        GraniteSchema.Field(name: name, schema: schema, required: required)
    }

    /// Slate's input schema with its `action` field as `field`, or without one.
    private func schema(action: GraniteSchema.Field?) -> GraniteSchema {
        .object((base.schema?.fields ?? []).compactMap { $0.name == "action" ? action : $0 })
    }

    func testAWellDeclaredPackageHasNoProblems() {
        XCTAssertEqual(AgentActionCheck.problems(of: SlatePackage.self), [])
        XCTAssertEqual(AgentActionCheck.problems(of: TintPackage.self), [])
        XCTAssertEqual(AgentActionCheck.problems(base), [])
        XCTAssertEqual(AgentActionCheck.problems(AgentWire.Entry(.package(AnyAgentPackage(MakerPackage.self)))), [])
        XCTAssertEqual(AgentActionCheck.problems(AgentWire.Entry(kind: .worker, word: "scout", summary: "s", module: "M", type: "M.Scout")), [])
        let own = AgentWire.Entry(kind: .package, word: "own", summary: "s", module: "M", type: "M.Own",
                                  schema: .object([field("action", .string, true)]))
        XCTAssertEqual(AgentActionCheck.problems(own), [], "an `action` field of its own, nothing declared: it answers as it did")
    }

    func testEachWayADeclarationBreaksIsSaid() {
        func with(_ change: (inout AgentWire.Entry) -> Void) -> [String] {
            var entry = base
            change(&entry)
            return AgentActionCheck.problems(entry)
        }
        func action(_ name: String, _ change: @escaping (inout AgentAction) -> Void) -> (inout AgentWire.Entry) -> Void {
            { entry in
                guard let index = entry.actions?.firstIndex(where: { $0.name == name }) else { return }
                change(&entry.actions![index])
            }
        }
        func themes(_ change: @escaping (inout AgentReference) -> Void) -> (inout AgentWire.Entry) -> Void {
            { entry in change(&entry.references![0]) }
        }
        let rows: [(reason: String, change: (inout AgentWire.Entry) -> Void)] = [
            ("`Outline` is not one lowercase word: an action is named as a word is", action("outline") { $0.name = "Outline" }),
            ("two actions are called `deck`: each name is said once", action("check") { $0.name = "deck" }),
            ("`action` is not a choice: an input that takes an action reads it as a `CaseIterable` `String` enum whose cases are its actions",
             { $0.schema = self.schema(action: self.field("action", .string)) }),
            ("`action` offers `print`, which no action declares",
             { $0.schema = self.schema(action: self.field("action", .choice(["outline", "deck", "export", "print"]))) }),
            ("`check` is not among `action`'s choices and is the default in no phase: no call can reach it", action("check") { $0.defaultIn = [] }),
            ("`action` is required, so no call leaves it out, and `outline` is the default in sourcing, strategizing: a required `action` has no defaults",
             { $0.schema = self.schema(action: self.field("action", .choice(["outline", "deck", "export"]), true)) }),
            ("the input takes no `action`, so slate declares one action, and it declares 4", { $0.schema = self.schema(action: nil) }),
            ("`deck` is the default in craft, and every call does it: the input takes no `action`",
             { $0.schema = self.schema(action: nil); $0.actions = $0.actions?.filter { $0.name == "deck" } }),
            ("`export` reads `size`, which the input does not take", action("export") { $0.reads = ["path", "size"] }),
            ("`export` requires `size`, which the input does not take", action("export") { $0.reads = nil; $0.required = ["path", "size"] }),
            ("`export` reads `directory`, which is the host's", action("export") { $0.reads = ["path", "directory"] }),
            ("`export` reads `action`, which names the action itself", action("export") { $0.reads = ["path", "action"] }),
            ("`export` requires `directory`, which is the host's", action("export") { $0.reads = nil; $0.required = ["directory"] }),
            ("`export` requires `action`, which names the action itself", action("export") { $0.reads = nil; $0.required = ["action"] }),
            ("`export` requires `path` and does not read it: a required field is one it reads", action("export") { $0.reads = ["theme"] }),
            ("`outline` is the default in `sourcing`, which slate does not list (it lists craft, test)", { $0.phases = [.craft, .test] }),
            ("`deck` acts and is the default in `strategizing`, where a call changes nothing", action("deck") { $0.defaultIn = [.strategizing, .craft] }),
            ("`export` makes `epub`, which slate does not declare in `makes`", action("export") { $0.makes = ["pdf", "epub"] }),
            ("`outline` looks and makes `deck`: a call that changes nothing makes nothing", action("outline") { $0.makes = ["deck"] }),
            ("`deck` gives `paths`, which the answer standard reserves", action("deck") { $0.gives = ["deck", "paths"] }),
            ("`deck` gives `deck` twice: a key is given always or maybe, once", action("deck") { $0.mayGive = ["deck"] }),
            ("`deck` gives `slides`, which its Output does not carry as its decoding reads it", action("deck") { $0.gives = ["deck", "slides"] }),
            ("`output` carries `extra`, which no action gives",
             { $0.output = .object(($0.output?.fields ?? []) + [self.field("extra", .string)]) }),
            ("`check` knows `fonts`, which slate does not declare in `references`", action("check") { $0.knows = ["fonts"] }),
            ("`Themes` is not one lowercase word: a reference is named as a word is", themes { $0.name = "Themes" }),
            ("`themes`'s `by` is not one lowercase word", themes { $0.by = "Name" }),
            ("two references are called `themes`", { $0.references = ($0.references ?? []) + ($0.references ?? []) }),
            ("`themes` is read from nowhere: `from` names `ask` or input fields", themes { $0.from = [] }),
            ("`themes` is read from `style`, which the input does not take", themes { $0.from = ["ask", "style"] }),
            ("`themes` is read from `directory`, which is the host's", themes { $0.from = ["directory"] }),
            ("`themes` is read from `action`, which names the action itself", themes { $0.from = ["action"] }),
            ("`themes` has a row with no key", themes { $0.rows.append(.init("")) }),
            ("`themes` has two rows keyed `harbor`", themes { $0.rows.append(.init("harbor")) }),
            ("`themes` is read from `theme`, whose choices are `harbor`, `ledger`, and its rows are keyed `harbor`: one row per choice",
             themes { $0.rows.removeLast() }),
            ("`themes` row `harbor` answers `verdict`, which `deck` does not give", themes { $0.rows[0].answers["verdict"] = .string("fine") }),
            ("`themes` row `harbor`: `deck.font` is `comic`, where slate gives one of `serif`, `sans`",
             themes { $0.rows[0].answers["deck"] = .object(["font": .string("comic")]) }),
            ("`themes` row `harbor`: `deck.shade` is not a field slate gives",
             themes { $0.rows[0].answers["deck"] = .object(["font": .string("serif"), "shade": .string("blue")]) }),
            ("`themes` is known by no action", action("deck") { $0.knows = [] }),
        ]
        for row in rows {
            let said = with(row.change)
            XCTAssertTrue(said.contains(row.reason), "\(row.reason)\n  said: \(said)")
        }
        XCTAssertEqual(with(themes { $0.rows[0].answers["deck"] = .object(["font": .string("sans")]) }), [],
                       "a row sets part of a value: no field is demanded")
        let array = with { $0.schema = .object(($0.schema?.fields ?? []).map { $0.name == "theme" ? self.field("theme", .array(.choice(["harbor", "ledger", "atlas"]))) : $0 }) }
        XCTAssertTrue(array.contains("`themes` is read from `theme`, whose choices are `harbor`, `ledger`, `atlas`, and its rows are keyed `harbor`, `ledger`: one row per choice"),
                      "\(array)")
    }

    func testTheTwoRulesOnlyALinkedTypeCanShow() {
        XCTAssertEqual(AgentActionCheck.problems(of: Sized.self),
                       ["sized declares actions, and its Output is not an `AgentAnswer`: an answer held to an action is a `granite-answer/1` answer"])
        XCTAssertEqual(AgentActionCheck.problems(of: Swatched.self),
                       ["`swatch` is read only up to `swatch.colour`: a value there cannot be made from nothing, so conform its type to `GraniteSchemaPlaceholder`"])
        XCTAssertEqual(AgentActionCheck.problems(AgentWire.Entry(.package(AnyAgentPackage(Swatched.self)))), [], "the entry alone cannot see either")
    }
}
