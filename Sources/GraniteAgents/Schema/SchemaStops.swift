//  WHAT: Where a schema's walk ended, kept by every recorder of one walk (`SchemaDecoder`) and read by
//        `GraniteSchema.stops(of:)`.
//  PIN:  THE INNERMOST STOP IS THE ONE (2026-12-06). A required value that could not be made because a value inside it
//        could not is not said again: `spec` is not added after `spec.accent`. Paths are written as a reader names a key
//        in an answer: `plan.blocks[].title`.

import Foundation

/// The coding paths at which a schema's walk ended: a required value its type could not make from nothing.
final class SchemaStops {
    /// Each stop's path, innermost first.
    private(set) var paths: [String] = []

    /// Records the stop at `path`, unless a stop inside it is already recorded.
    func add(_ path: [CodingKey]) {
        let text = Self.text(path)
        let inside = paths.contains { $0 == text || text.isEmpty || $0.hasPrefix(text + ".") || $0.hasPrefix(text + "[") }
        if !inside { paths.append(text) }
    }

    /// A path's text: a key with an `intValue` is `[]`, any other is `.name`, with no leading dot.
    static func text(_ path: [CodingKey]) -> String {
        path.reduce(into: "") { text, key in
            if key.intValue != nil { text += "[]" } else { text += (text.isEmpty ? "" : ".") + key.stringValue }
        }
    }
}
