//  WHAT: A type that cannot be made from nothing, naming a value to stand in for it, so the schema probe
//        (`SchemaDecoder`) walks past it and records what its owner reads after it.
//  PIN:  ONLY THE WALK SEES IT (2026-12-06). The stand-in is made when a schema is read, never when a call decodes; a
//        type whose walk stopped without one is named by `GraniteSchema.stops(of:)`.

import Foundation

/// A type whose decoding cannot make a value from nothing (a colour that must parse), naming one to stand in, so a
/// schema read past it records the fields after it.
public protocol GraniteSchemaPlaceholder: Decodable {
    static var placeholder: Self { get }
}
