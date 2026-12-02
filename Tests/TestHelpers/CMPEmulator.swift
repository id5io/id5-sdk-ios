import Foundation

/// Writes IAB CMP keys to `UserDefaults.standard`, exactly as a real CMP SDK would. The SDK
/// reads back through the production `CmpConsentProvider`, which also targets `.standard` —
/// so we exercise the real consent-read path without inserting any test-only seams into
/// production code.
public final class CMPEmulator: @unchecked Sendable {

    public static let iabKeys = [
        "IABTCF_gdprApplies",
        "IABTCF_TCString",
        "IABTCF_PurposeConsents",
        "IABTCF_VendorConsents",
        "IABGPP_TCFEU2_PurposeConsents",
        "IABGPP_TCFEU2_VendorConsents",
        "IABUSPrivacy_String",
        "IABGPP_HDR_GppString",
        "IABGPP_GppSID"
    ]

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func reset() {
        for key in Self.iabKeys {
            defaults.removeObject(forKey: key)
        }
    }

    @discardableResult
    public func setConsent(_ consent: ConsentData) -> CMPEmulator {
        if let value = consent.gdprApplies {
            defaults.set(value ? 1 : 0, forKey: "IABTCF_gdprApplies")
        }
        if let value = consent.tcString {
            defaults.set(value, forKey: "IABTCF_TCString")
        }
        if let value = consent.purposeConsents {
            defaults.set(value, forKey: "IABTCF_PurposeConsents")
        }
        if let value = consent.vendorConsents {
            defaults.set(value, forKey: "IABTCF_VendorConsents")
        }
        if let value = consent.usPrivacy {
            defaults.set(value, forKey: "IABUSPrivacy_String")
        }
        if let value = consent.gppString {
            defaults.set(value, forKey: "IABGPP_HDR_GppString")
        }
        if let value = consent.gppSid {
            defaults.set(value, forKey: "IABGPP_GppSID")
        }
        if let value = consent.gppTcfEu2PurposeConsents {
            defaults.set(value, forKey: "IABGPP_TCFEU2_PurposeConsents")
        }
        if let value = consent.gppTcfEu2VendorConsents {
            defaults.set(value, forKey: "IABGPP_TCFEU2_VendorConsents")
        }
        return self
    }
}
