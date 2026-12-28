import Foundation
import ID5SDKCore

/// Converts the EIDs of an ``ID5Id`` into OpenRTB EID JSON objects.
enum EidJSON {
    /// Name of the EID that carries the ID5 ID.
    static let id5IdName = "id5id"

    /// The EIDs of `id5Id` as JSON objects: `id5id` first, the others ordered by name.
    /// Skips an EID that is not a JSON object or has no non-empty `source` string.
    static func objects(of id5Id: ID5Id?) -> [[String: Any]] {
        guard let id5Id else { return [] }
        return orderedNames(id5Id.eids.keys).compactMap { name in
            guard
                let data = id5Id.eids[name],
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let source = object["source"] as? String,
                !source.isEmpty
            else { return nil }
            return object
        }
    }

    private static func orderedNames(_ names: Dictionary<String, Data>.Keys) -> [String] {
        names.sorted { lhs, rhs in
            if lhs == id5IdName || rhs == id5IdName {
                return lhs == id5IdName && rhs != id5IdName
            }
            return lhs < rhs
        }
    }
}
