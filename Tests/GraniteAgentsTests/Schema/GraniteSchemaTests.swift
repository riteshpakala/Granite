import Foundation
import XCTest
@testable import GraniteAgents

/// A type's schema is read off its own decoding: what it reads with `decode` is required, what it reads
/// with `decodeIfPresent` is not, an enum that lists its `String` cases is a choice, and the walk stops
/// where a required field cannot be made.
final class GraniteSchemaTests: XCTestCase {
    struct Flat: Decodable { var name: String; var count: Int; var ratio: Double; var on: Bool; var note: String? }

    enum Tone: String, Codable, CaseIterable { case warm, cool }

    struct Nested: Decodable {
        struct Inner: Decodable { var depth: Int? }
        var tone: Tone
        var tones: [Tone]?
        var inner: Inner
    }

    /// Validates its path before it reads what comes after it.
    struct Checked: Decodable {
        enum CodingKeys: CodingKey { case path, after }
        var path: String
        var after: Int
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            path = try container.decode(String.self, forKey: .path)
            guard !path.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .path, in: container, debugDescription: "empty") }
            after = try container.decode(Int.self, forKey: .after)
        }
    }

    /// A colour that must parse: made from nothing, it throws.
    struct Colour: Decodable {
        var hex: String
        init(from decoder: Decoder) throws {
            hex = try decoder.singleValueContainer().decode(String.self)
            guard hex.hasPrefix("#") else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a colour")) }
        }
    }

    /// The same colour, naming a stand-in for the walk.
    struct HeldColour: GraniteSchemaPlaceholder {
        var hex: String
        static var placeholder: HeldColour { HeldColour(hex: "#000000") }
        init(hex: String) { self.hex = hex }
        init(from decoder: Decoder) throws {
            hex = try decoder.singleValueContainer().decode(String.self)
            guard hex.hasPrefix("#") else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a colour")) }
        }
    }

    /// A must-parse colour followed by two more fields, inside a required object.
    struct Painted: Decodable {
        struct Inner: Decodable { var colour: Colour; var size: Int; var name: String? }
        var inner: Inner
    }

    struct HeldPainted: Decodable {
        struct Inner: Decodable { var colour: HeldColour; var size: Int; var name: String? }
        var inner: Inner
    }

    /// A colour inside a list's element, read only up to it.
    struct Listed: Decodable {
        struct Block: Decodable { var title: String; var colour: Colour }
        var blocks: [Block]?
        var after: Int
    }

    private func field(_ name: String, _ schema: GraniteSchema, _ required: Bool) -> GraniteSchema.Field {
        GraniteSchema.Field(name: name, schema: schema, required: required)
    }

    func testAFlatTypeIsItsFieldsInOrder() {
        XCTAssertEqual(GraniteSchema.of(Flat.self), .object([
            field("name", .string, true), field("count", .integer, true), field("ratio", .number, true),
            field("on", .boolean, true), field("note", .string, false),
        ]))
    }

    func testChoicesArraysAndNestedObjects() {
        XCTAssertEqual(GraniteSchema.of(Nested.self), .object([
            field("tone", .choice(["warm", "cool"]), true),
            field("tones", .array(.choice(["warm", "cool"])), false),
            field("inner", .object([field("depth", .integer, false)]), true),
        ]))
        XCTAssertEqual(GraniteSchema.of([String].self), .array(.string))
    }

    func testTheWalkStopsWhereARequiredFieldCannotBeMade() {
        XCTAssertEqual(GraniteSchema.of(Checked.self), .object([field("path", .string, true)]),
                       "the empty path failed its own check, so `after` was never read")
    }

    func testJSONSchemaSaysNotesAndHidesWhatTheHostFills() throws {
        let data = GraniteSchema.of(EchoPackage.Input.self).jsonSchema(notes: EchoPackage.fields, hiding: ["directory"])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let properties = try XCTUnwrap(json["properties"] as? [String: [String: Any]])
        XCTAssertEqual(Set(properties.keys), ["text", "times", "delay"])
        XCTAssertEqual(properties["text"]?["type"] as? String, "string")
        XCTAssertEqual(properties["text"]?["description"] as? String, "what to say")
        XCTAssertEqual(properties["delay"]?["type"] as? String, "number")
        XCTAssertEqual(json["required"] as? [String], ["text"])
    }

    func testAPlaceholderCarriesTheWalkPastATypeThatMustParse() {
        XCTAssertEqual(GraniteSchema.of(HeldPainted.self), .object([
            field("inner", .object([field("colour", .string, true), field("size", .integer, true), field("name", .string, false)]), true),
        ]), "the stand-in let the walk read on to the fields after the colour")
        XCTAssertEqual(GraniteSchema.of(Painted.self), .object([field("inner", .object([field("colour", .string, true)]), true)]))
        XCTAssertEqual(GraniteSchema.stops(of: HeldPainted.self), [])
    }

    func testAStoppedWalkIsNamed() {
        XCTAssertEqual(GraniteSchema.stops(of: Painted.self), ["inner.colour"], "the innermost stop, not the object it stopped")
        XCTAssertEqual(GraniteSchema.stops(of: Listed.self), ["blocks[].colour"], "a list's element is `[]`")
        XCTAssertEqual(GraniteSchema.of(Listed.self).fields.map(\.name), ["blocks", "after"], "an optional list that stopped does not stop its owner")
        XCTAssertEqual(GraniteSchema.stops(of: Flat.self), [])
    }

    func testAValueIsHeldToItsSchema() {
        let tone = GraniteSchema.choice(["warm", "cool"])
        let card = GraniteSchema.object([field("name", .string, true), field("count", .integer, false)])
        let rows: [(GraniteSchema, AgentJSON, whole: [String], part: [String])] = [
            (.any, .array([.null]), [], []),
            (.string, .string("a"), [], []),
            (.string, .integer(1), ["`v` is an integer, where agent gives a string"], ["`v` is an integer, where agent gives a string"]),
            (.integer, .integer(1), [], []),
            (.integer, .number(1.5), ["`v` is a number, where agent gives an integer"], ["`v` is a number, where agent gives an integer"]),
            (.number, .integer(12), [], []),
            (.number, .number(1.5), [], []),
            (.number, .string("1"), ["`v` is a string, where agent gives a number"], ["`v` is a string, where agent gives a number"]),
            (.boolean, .bool(true), [], []),
            (.boolean, .object([:]), ["`v` is an object, where agent gives a boolean"], ["`v` is an object, where agent gives a boolean"]),
            (tone, .string("warm"), [], []),
            (tone, .string("beige"), ["`v` is `beige`, where agent gives one of `warm`, `cool`"], ["`v` is `beige`, where agent gives one of `warm`, `cool`"]),
            (tone, .bool(false), ["`v` is a boolean, where agent gives one of `warm`, `cool`"], ["`v` is a boolean, where agent gives one of `warm`, `cool`"]),
            (.array(tone), .array([.string("warm"), .string("hot")]), ["`v[1]` is `hot`, where agent gives one of `warm`, `cool`"],
             ["`v[1]` is `hot`, where agent gives one of `warm`, `cool`"]),
            (.array(.string), .string("a"), ["`v` is a string, where agent gives a list"], ["`v` is a string, where agent gives a list"]),
            (.object([]), .object(["any": .integer(1)]), [], []),
            (.object([]), .array([]), ["`v` is a list, where agent gives an object"], ["`v` is a list, where agent gives an object"]),
            (card, .object(["name": .string("a"), "count": .null]), [], []),
            (card, .object(["count": .integer(1)]), ["`v.name` is missing, which agent gives"], []),
            (card, .object(["name": .null]), ["`v.name` is missing, which agent gives"], []),
            (card, .object(["name": .string("a"), "extra": .bool(true)]), [], ["`v.extra` is not a field agent gives"]),
            (card, .object(["name": .integer(3)]), ["`v.name` is an integer, where agent gives a string"], ["`v.name` is an integer, where agent gives a string"]),
        ]
        for (schema, value, whole, part) in rows {
            XCTAssertEqual(schema.problems(in: value, at: "v", word: "agent"), whole, "\(schema) \(value)")
            XCTAssertEqual(schema.problems(in: value, at: "v", word: "agent", part: true), part, "part: \(schema) \(value)")
        }
    }
}
