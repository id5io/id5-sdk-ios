import Foundation

/// Mutable consent configuration consumed by `CMPEmulator`. Optional fields default to nil
/// so each test sets only the values relevant to its scenario.
public struct ConsentData: Sendable {

    public var gdprApplies: Bool?
    public var tcString: String?
    public var purposeConsents: String?
    public var vendorConsents: String?
    public var usPrivacy: String?
    public var gppString: String?
    public var gppSid: String?
    public var gppTcfEu2PurposeConsents: String?
    public var gppTcfEu2VendorConsents: String?

    public init() {}

    public var expectedGdprValue: Int? {
        gdprApplies.map { $0 ? 1 : 0 }
    }

    /// 131-char vendor bitstring with ID5 (vendor id 131) set; every other vendor zero.
    public static let vendorAllowingId5 = String(repeating: "0", count: 130) + "1"

    public static var gdprNotApplicable: ConsentData {
        var data = ConsentData()
        data.gdprApplies = false
        return data
    }

    public static func gdprConsentGranted(_ tcString: String) -> ConsentData {
        var data = ConsentData()
        data.gdprApplies = true
        data.tcString = tcString
        data.purposeConsents = "1"
        data.vendorConsents = vendorAllowingId5
        return data
    }

    public static func gdprConsentDenied(_ tcString: String) -> ConsentData {
        var data = ConsentData()
        data.gdprApplies = true
        data.tcString = tcString
        data.purposeConsents = "0"
        data.vendorConsents = vendorAllowingId5
        return data
    }

    public static func withGpp(_ gppString: String, _ gppSid: String) -> ConsentData {
        var data = ConsentData()
        data.gppString = gppString
        data.gppSid = gppSid
        return data
    }
}
