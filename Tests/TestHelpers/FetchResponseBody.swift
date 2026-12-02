import Foundation

/// Mutable JSON body for the ID5 fetch endpoint. Defaults are valid; tests mutate only the
/// fields they care about and call `toJSON()`.
public struct FetchResponseBody: @unchecked Sendable {

    public var universalUid: String? = "default-uid"
    public var signature: String? = "default-sig"
    public var maxAgeSec: Int = 7200
    public var jurisdiction: String? = "gdpr"
    public var id5Consent: Bool = true
    public var createdAt: String? = "2025-01-01T00:00:00Z"
    /// Optional `ids` object — keys are EID names (`id5id`, `euid`, ...). Values are
    /// arbitrary JSON-serializable dictionaries/arrays/scalars.
    public var ids: [String: Any]?

    public init() {}

    public func toJSON() -> String {
        var dict: [String: Any] = [:]
        if let universalUid { dict["universal_uid"] = universalUid }
        if let signature { dict["signature"] = signature }
        if let createdAt { dict["created_at"] = createdAt }

        var privacy: [String: Any] = ["id5_consent": id5Consent]
        if let jurisdiction { privacy["jurisdiction"] = jurisdiction }
        dict["privacy"] = privacy

        dict["cache_control"] = ["max_age_sec": maxAgeSec]

        if let ids { dict["ids"] = ids }

        let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
