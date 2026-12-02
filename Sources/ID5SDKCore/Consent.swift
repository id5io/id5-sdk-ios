import Foundation

/// Snapshot of the host's IAB consent state at a point in time.
///
/// Produced by a ``ConsentProvider``. Carries the same fields the default provider reads from
/// `UserDefaults.standard` (`IABTCF_*`, `IABGPP_*`, `IABUSPrivacy_String`). Used by the SDK to
/// decide whether to fetch and whether to use the on-device cache.
///
/// Every IAB field is a typed ``ConsentSignal`` wrapper rather than a raw `String?`. Each
/// wrapper exposes the raw value via ``ConsentSignal/raw`` and uses a per-type `none`
/// sentinel (e.g. ``TcfConsentString/none``) to represent "CMP did not write the key". Use
/// ``ofRaw(gdprApplies:tcfConsentString:purposeConsents:vendorConsents:usPrivacyString:gppString:gppSid:)``
/// to build a `Consent` from raw `String?` values.
public struct Consent: Sendable, Equatable {

    /// `IABTCF_gdprApplies`: `true` when GDPR applies, `false` when it does not, `nil` when
    /// undeclared. The SDK also treats GPP section `2` (TCFEU2) active as "GDPR applies".
    public let gdprApplies: Bool?

    /// `IABTCF_TCString`: TCF v2 consent string.
    public let tcfConsentString: TcfConsentString

    /// Per-purpose consent bits, sourced from `IABTCF_PurposeConsents` (or the GPP-nested
    /// `IABGPP_TCFEU2_PurposeConsents` when no TCF v2 string is present).
    public let purposeConsents: PurposeConsents

    /// Per-vendor consent bits (1-indexed, bit 131 = ID5), sourced from
    /// `IABTCF_VendorConsents` (or the GPP-nested `IABGPP_TCFEU2_VendorConsents` when no TCF
    /// v2 string is present).
    public let vendorConsents: VendorConsents

    /// `IABUSPrivacy_String`: US Privacy (CCPA) string.
    public let usPrivacyString: UsPrivacyString

    /// `IABGPP_HDR_GppString`: GPP consent envelope.
    public let gppString: GppString

    /// `IABGPP_GppSID`: GPP active section IDs (section `2` is TCFEU2).
    public let gppSid: GppSid

    /// ID5's vendor identifier on the IAB Global Vendor List.
    private static let id5VendorId = 131

    public init(
        gdprApplies: Bool? = nil,
        tcfConsentString: TcfConsentString = .none,
        purposeConsents: PurposeConsents = .none,
        vendorConsents: VendorConsents = .none,
        usPrivacyString: UsPrivacyString = .none,
        gppString: GppString = .none,
        gppSid: GppSid = .none
    ) {
        self.gdprApplies = gdprApplies
        self.tcfConsentString = tcfConsentString
        self.purposeConsents = purposeConsents
        self.vendorConsents = vendorConsents
        self.usPrivacyString = usPrivacyString
        self.gppString = gppString
        self.gppSid = gppSid
    }

    /// Convenience factory from raw `String?` values. Wraps each value in its typed
    /// ``ConsentSignal`` via the corresponding `of(_:)` factory (mapping `nil` to `none`).
    public static func ofRaw(
        gdprApplies: Bool? = nil,
        tcfConsentString: String? = nil,
        purposeConsents: String? = nil,
        vendorConsents: String? = nil,
        usPrivacyString: String? = nil,
        gppString: String? = nil,
        gppSid: String? = nil
    ) -> Consent {
        return Consent(
            gdprApplies: gdprApplies,
            tcfConsentString: .of(tcfConsentString),
            purposeConsents: .of(purposeConsents),
            vendorConsents: .of(vendorConsents),
            usPrivacyString: .of(usPrivacyString),
            gppString: .of(gppString),
            gppSid: .of(gppSid)
        )
    }

    /// Whether the SDK may read/write device storage under this consent snapshot.
    ///
    /// Under GDPR (`gdprApplies == true` or GPP section `2` active) both signals must be
    /// explicit grants:
    /// - Purpose 1 ("Store and/or access information on a device"), and
    /// - vendor consent for ID5 (GVL id 131).
    ///
    /// Outside GDPR access is always allowed. The TCF vendor list is a GDPR-only construct
    /// and `IABTCF_PurposeConsents` carried by a non-GDPR CMP is not considered
    /// authoritative for the SDK's device-storage decision.
    public func canAccessDevice() -> Bool {
        if !gdprAppliesEffective { return true }
        return purposeConsents.granted(1) == true
            && vendorConsents.granted(Self.id5VendorId) == true
    }

    private var gdprAppliesEffective: Bool {
        if gdprApplies == true { return true }
        return gppSid.contains(2)
    }

    /// SHA-256 hex digest of this snapshot. Used by the cache to detect consent changes
    /// between writes; opaque to the host.
    public func digest() -> String {
        let fields: [String] = [
            gdprApplies.map { $0 ? "true" : "false" } ?? "nil",
            tcfConsentString.raw ?? "",
            purposeConsents.raw ?? "",
            vendorConsents.raw ?? "",
            usPrivacyString.raw ?? "",
            gppString.raw ?? "",
            gppSid.raw ?? ""
        ]
        let toString = fields.joined(separator: "\0")
        let hash = SHA256.hash(data: Data(toString.utf8))
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

/// Source of IAB consent values consumed by the SDK.
///
/// The default provider reads `UserDefaults.standard` populated by the host's CMP. Implement
/// a custom provider when consent comes from somewhere else (a non-IAB CMP, a wrapping
/// library, a server-pushed value, tests).
///
/// The provider must be safe to call from any thread and must return quickly; the SDK calls
/// it from its hot path. Return `nil` to signal "consent not yet available"; the SDK then
/// polls until the snapshot becomes complete or ``ProviderConfig/consentTimeoutMs`` elapses.
public protocol ConsentProvider: Sendable {
    /// The current consent snapshot, or `nil` when no complete snapshot is available yet.
    func getConsent() -> Consent?
}

/// Built-in ``ConsentProvider`` factories.
public enum ConsentProviders {

    /// Returns a provider that yields the supplied ``Consent`` on every call. Useful for
    /// tests or for hosts that derive consent from a non-IAB source and want to feed it to
    /// the SDK explicitly.
    public static func constant(_ consent: Consent) -> any ConsentProvider {
        return ConstantConsent(consent)
    }

    /// Default provider: reads IAB TCF v2 / GPP / US Privacy keys from `UserDefaults.standard`,
    /// populated by the host's CMP. See `README.md` ("Consent" section) for the list of keys.
    public static func cmp() -> any ConsentProvider {
        return CmpConsentProvider()
    }
}

internal struct ConstantConsent: ConsentProvider {
    private let consent: Consent

    internal init(_ consent: Consent) {
        self.consent = consent
    }

    func getConsent() -> Consent? {
        return self.consent
    }
}

internal struct CmpConsentProvider: ConsentProvider, @unchecked Sendable {

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func getConsent() -> Consent? {
        let gdprApplies: Bool? = switch userDefaults.object(forKey: "IABTCF_gdprApplies") as? Int {
        case 1: true
        case 0: false
        default: nil
        }
        let tcString: String? = userDefaults.string(forKey: "IABTCF_TCString")
        let tcfPurposeConsents = userDefaults.string(forKey: "IABTCF_PurposeConsents")
        let tcfVendorConsents = userDefaults.string(forKey: "IABTCF_VendorConsents")
        let gppTcfEu2PurposeConsents = userDefaults.string(forKey: "IABGPP_TCFEU2_PurposeConsents")
        let gppTcfEu2VendorConsents = userDefaults.string(forKey: "IABGPP_TCFEU2_VendorConsents")
        let usPrivacyString: String? = userDefaults.string(forKey: "IABUSPrivacy_String")
        let gppString: String? = userDefaults.string(forKey: "IABGPP_HDR_GppString")
        let gppSid: String? = userDefaults.string(forKey: "IABGPP_GppSID")

        if gdprApplies == nil && gppString == nil {
            return nil
        }
        if gdprApplies == true && tcString == nil {
            return nil
        }
        if (gppString == nil) != (gppSid == nil) {
            return nil
        }
        if tcString != nil && tcfPurposeConsents == nil {
            return nil
        }
        if tcString != nil && tcfVendorConsents == nil {
            return nil
        }

        let useGppTcfEu2Fallback = tcString == nil
            && (gppSid?.split(separator: "_").contains("2") ?? false)

        let purposeConsents: String?
        let vendorConsents: String?
        if tcString != nil {
            purposeConsents = tcfPurposeConsents
            vendorConsents = tcfVendorConsents
        } else if useGppTcfEu2Fallback {
            purposeConsents = gppTcfEu2PurposeConsents
            vendorConsents = gppTcfEu2VendorConsents
        } else {
            purposeConsents = nil
            vendorConsents = nil
        }
        return Consent.ofRaw(gdprApplies: gdprApplies,
                             tcfConsentString: tcString,
                             purposeConsents: purposeConsents,
                             vendorConsents: vendorConsents,
                             usPrivacyString: usPrivacyString,
                             gppString: gppString,
                             gppSid: gppSid)
    }
}
