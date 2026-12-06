//  WHAT: Where the schema probe's walk of a type ended: the paths `GraniteSchema.of` could not read past, so an agent
//        can see which part of its answer is untyped and give the type that stopped it a stand-in
//        (`GraniteSchemaPlaceholder`).

import Foundation

extension GraniteSchema {
    /// Where the walk of `type`'s decoding ended at a required value it could not make from nothing, as coding paths,
    /// innermost first; empty when it read to the end.
    public static func stops<T: Decodable>(of type: T.Type) -> [String] {
        let decoder = SchemaDecoder()
        _ = decoder.probe(type, at: nil)
        return decoder.stops.paths
    }
}
