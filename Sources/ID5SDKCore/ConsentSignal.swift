import Foundation

/// Shape shared by the typed IAB consent signals carried by ``Consent``.
///
/// Each conforming type wraps the raw value as written by the CMP (a TC string, a TCF
/// bitstring, a GPP envelope, ...) and may expose structured accessors on top — for example
/// ``PurposeConsents/granted(_:)``, ``VendorConsents/granted(_:)``, ``GppSid/contains(_:)``.
///
/// "CMP did not write the key" is represented by a per-type `none` sentinel whose `raw` is
/// `nil`. Use `of(_:)` on each concrete type to wrap a raw value (mapping `nil` to `none`).
public protocol ConsentSignal: Sendable, Equatable, CustomStringConvertible {
    associatedtype RawValue: Sendable & Equatable

    /// The raw value as written by the CMP, or `nil` when the key was not set.
    var raw: RawValue? { get }
}

extension ConsentSignal where RawValue == String {
    public var description: String {
        "\(Self.self)(\(raw ?? "nil"))"
    }
}

/// TCF v2 transparency-and-consent string (`IABTCF_TCString`). Carried as an opaque base64url
/// payload for forwarding to the server.
public struct TcfConsentString: ConsentSignal {
    public let raw: String?

    /// Sentinel for "CMP did not write the key". ``raw`` is `nil`.
    public static let none = TcfConsentString(raw: nil)

    private init(raw: String?) { self.raw = raw }

    public static func of(_ raw: String?) -> TcfConsentString {
        return raw.map(TcfConsentString.init(raw:)) ?? .none
    }
}

/// TCF v2 `IABTCF_PurposeConsents` bitstring. Each character is `'1'` (granted) or `'0'`
/// (denied); the first character is Purpose 1, the second is Purpose 2, and so on.
public struct PurposeConsents: ConsentSignal {
    public let raw: String?

    /// Sentinel for "CMP did not write the key". ``raw`` is `nil`; ``granted(_:)`` always
    /// returns `nil`.
    public static let none = PurposeConsents(raw: nil)

    private init(raw: String?) { self.raw = raw }

    public static func of(_ raw: String?) -> PurposeConsents {
        return raw.map(PurposeConsents.init(raw:)) ?? .none
    }

    /// Whether the given purpose id (1-indexed) is explicitly granted. Returns `nil` when the
    /// bitstring is empty or shorter than the requested index — both meaning "not declared"
    /// per the IAB spec.
    public func granted(_ purposeId: Int) -> Bool? {
        return Self.bit(in: raw, at: purposeId - 1)
    }

    static func bit(in bitstring: String?, at index: Int) -> Bool? {
        guard let bitstring, !bitstring.isEmpty, index >= 0, index < bitstring.count else {
            return nil
        }
        let position = bitstring.index(bitstring.startIndex, offsetBy: index)
        return bitstring[position] == "1"
    }
}

/// TCF v2 `IABTCF_VendorConsents` bitstring. Each character is `'1'` (granted) or `'0'`
/// (denied); the index of a character corresponds to the vendor id on the IAB Global Vendor
/// List (1-indexed).
public struct VendorConsents: ConsentSignal {
    public let raw: String?

    /// Sentinel for "CMP did not write the key". ``raw`` is `nil`; ``granted(_:)`` always
    /// returns `nil`.
    public static let none = VendorConsents(raw: nil)

    private init(raw: String?) { self.raw = raw }

    public static func of(_ raw: String?) -> VendorConsents {
        return raw.map(VendorConsents.init(raw:)) ?? .none
    }

    /// Whether the given vendor id (1-indexed by GVL) is explicitly granted. Returns `nil`
    /// when the bitstring is shorter than the requested index — the CMP has not produced a
    /// verdict for this vendor.
    public func granted(_ vendorId: Int) -> Bool? {
        return PurposeConsents.bit(in: raw, at: vendorId - 1)
    }
}

/// CCPA / US Privacy string (e.g. `"1YNN"`) as written by the CMP under
/// `IABUSPrivacy_String`. Carried opaquely; the SDK does not interpret it locally and
/// forwards it to the server which makes the per-jurisdiction decisions.
public struct UsPrivacyString: ConsentSignal {
    public let raw: String?

    /// Sentinel for "CMP did not write the key". ``raw`` is `nil`.
    public static let none = UsPrivacyString(raw: nil)

    private init(raw: String?) { self.raw = raw }

    public static func of(_ raw: String?) -> UsPrivacyString {
        return raw.map(UsPrivacyString.init(raw:)) ?? .none
    }
}

/// GPP consent string (`IABGPP_HDR_GppString`). The base64-packed envelope carries one or
/// more jurisdiction-specific sections. The SDK keeps it opaque for forwarding; per-section
/// flat keys (e.g. ``PurposeConsents`` / ``VendorConsents`` for TCFEU2) are extracted by the
/// CMP and surfaced separately.
public struct GppString: ConsentSignal {
    public let raw: String?

    /// Sentinel for "CMP did not write the key". ``raw`` is `nil`.
    public static let none = GppString(raw: nil)

    private init(raw: String?) { self.raw = raw }

    public static func of(_ raw: String?) -> GppString {
        return raw.map(GppString.init(raw:)) ?? .none
    }
}

/// Parsed view of the `IABGPP_GppSID` value: the list of GPP section IDs the CMP signals as
/// active for the current jurisdiction.
public struct GppSid: ConsentSignal {
    public let raw: String?
    private let sections: Set<Int>

    /// Sentinel for "CMP did not write the key". ``raw`` is `nil`; ``contains(_:)`` always
    /// returns `false`.
    public static let none = GppSid(raw: nil, sections: [])

    /// Parses the raw GPP SID string (e.g. `"2"`, `"1_2"`). Non-numeric segments are skipped.
    /// Returns ``none`` when `raw` is `nil`.
    public static func of(_ raw: String?) -> GppSid {
        guard let raw else { return .none }
        let parsed = raw.split(separator: "_").compactMap { Int($0) }
        return GppSid(raw: raw, sections: Set(parsed))
    }

    /// Whether the given GPP section id appears in the SID list.
    public func contains(_ section: Int) -> Bool {
        return sections.contains(section)
    }

    public static func == (lhs: GppSid, rhs: GppSid) -> Bool {
        return lhs.raw == rhs.raw
    }
}
