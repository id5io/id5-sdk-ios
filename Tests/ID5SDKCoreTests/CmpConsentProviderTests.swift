import Foundation
import Testing
@testable import ID5SDKCore

@Suite("CmpConsentProviderTests")
// swiftlint:disable:next type_body_length
struct CmpConsentProviderTests {

    @Test("no CMP at all → nil")
    func noCmpAtAll() {
        let defaults = Self.makeUserDefaults()
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GDPR applies but user hasn't decided yet → nil")
    func gdprAppliesButNoTcString() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: nil,
            gppSid: nil
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GPP sections active but string not yet written (GDPR does not apply) → nil")
    func gppSidWithoutGppString_gdprFalse() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 0,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: nil,
            gppSid: "2"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GPP sections active but string not yet written (GDPR unknown via -1) → nil")
    func gppSidWithoutGppString_gdprMinusOne() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: -1,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: nil,
            gppSid: "2"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GPP sections active but string not yet written (gdprApplies key missing) → nil")
    func gppSidWithoutGppString_gdprKeyMissing() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: nil,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: nil,
            gppSid: "2"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GDPR applies with TCString → Consent")
    func gdprAppliesWithTcString() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "1",
            usPrivacy: nil,
            gppString: nil,
            gppSid: nil,
            vendorConsents: Self.vendorAllowingId5
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.gdprApplies == true)
        #expect(consent?.tcfConsentString == .of("tcf-string"))
        #expect(consent?.purposeConsents == .of("1"))
        #expect(consent?.vendorConsents == .of(Self.vendorAllowingId5))
        #expect(consent?.canAccessDevice() == true)
    }

    @Test("GDPR does not apply → Consent with gdprApplies=false")
    func gdprDoesNotApply() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 0,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: nil,
            gppSid: nil
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.gdprApplies == false)
    }

    @Test("GPP string present without GppSid (GDPR unknown) → nil")
    func gppStringWithoutGppSid_gdprUnknown() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: -1,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: nil
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GPP string present without GppSid (GDPR applies with valid TCF) → nil")
    func gppStringWithoutGppSid_gdprAppliesWithTcf() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "1",
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: nil
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("GppSid present without GppString (GDPR applies with valid TCF) → nil")
    func gppSidWithoutGppString_gdprAppliesWithTcf() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "1",
            usPrivacy: nil,
            gppString: nil,
            gppSid: "2"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("both GPP fields present → Consent")
    func bothGppFieldsPresent() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: -1,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "2"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.gdprApplies == nil)
        #expect(consent?.gppString == .of("gpp-string"))
        #expect(consent?.gppSid == .of("2"))
    }

    @Test("all fields populated → Consent with everything")
    func allFieldsPopulated() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "110",
            usPrivacy: "1YNN",
            gppString: "gpp-string",
            gppSid: "2",
            vendorConsents: Self.vendorAllowingId5
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.gdprApplies == true)
        #expect(consent?.tcfConsentString == .of("tcf-string"))
        #expect(consent?.purposeConsents == .of("110"))
        #expect(consent?.vendorConsents == .of(Self.vendorAllowingId5))
        #expect(consent?.usPrivacyString == .of("1YNN"))
        #expect(consent?.gppString == .of("gpp-string"))
        #expect(consent?.gppSid == .of("2"))
    }

    @Test("TCF partial — tcfString set without IABTCF_PurposeConsents → nil (R4)")
    func tcfStringWithoutPurposeConsents() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: nil,
            gppSid: nil
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("purposeConsents — GPP TCFEU2 fallback when no TCF and gppSid contains '2'")
    func purposeConsentsGppFallbackSingleSection() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: nil,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "2",
            gppTcfEu2PurposeConsents: "11111111111"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.purposeConsents == .of("11111111111"))
    }

    @Test("purposeConsents — GPP TCFEU2 fallback with underscore-separated multi-section gppSid")
    func purposeConsentsGppFallbackMultiSection() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: nil,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "2_8",
            gppTcfEu2PurposeConsents: "10000000000"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent()?.purposeConsents == .of("10000000000"))
    }

    @Test("purposeConsents — no GPP fallback when gppSid does not contain section '2'")
    func purposeConsentsNoFallbackWithoutTcfEu2() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: nil,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "8",
            gppTcfEu2PurposeConsents: "11111111111"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.purposeConsents == PurposeConsents.none)
    }

    @Test("purposeConsents — TCF primary wins over GPP TCFEU2 fallback when both present")
    func purposeConsentsTcfPrimaryWinsOverGpp() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "10101010101",
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "2",
            vendorConsents: Self.vendorAllowingId5,
            gppTcfEu2PurposeConsents: "11111111111"
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent()?.purposeConsents == .of("10101010101"))
    }

    @Test("TCF partial — tcfString set without IABTCF_VendorConsents → nil (R5)")
    func tcfStringWithoutVendorConsents() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "1",
            usPrivacy: nil,
            gppString: nil,
            gppSid: nil
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent() == nil)
    }

    @Test("vendorConsents — GPP TCFEU2 fallback when no TCF and gppSid contains '2'")
    func vendorConsentsGppFallback() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: nil,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "2",
            gppTcfEu2PurposeConsents: "11111111111",
            gppTcfEu2VendorConsents: Self.vendorAllowingId5
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        let consent = provider.getConsent()

        #expect(consent != nil)
        #expect(consent?.vendorConsents == .of(Self.vendorAllowingId5))
    }

    @Test("vendorConsents — no GPP fallback when gppSid does not contain section '2'")
    func vendorConsentsNoFallbackWithoutTcfEu2() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: nil,
            tcfString: nil,
            purposeConsents: nil,
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "8",
            gppTcfEu2VendorConsents: Self.vendorAllowingId5
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent()?.vendorConsents == VendorConsents.none)
    }

    @Test("vendorConsents — TCF primary wins over GPP TCFEU2 fallback when both present")
    func vendorConsentsTcfPrimaryWinsOverGpp() {
        let defaults = Self.makeUserDefaults()
        Self.writePrefs(
            defaults,
            gdprApplies: 1,
            tcfString: "tcf-string",
            purposeConsents: "1",
            usPrivacy: nil,
            gppString: "gpp-string",
            gppSid: "2",
            vendorConsents: Self.vendorAllowingId5,
            gppTcfEu2PurposeConsents: "11111111111",
            gppTcfEu2VendorConsents: Self.vendorDenyingId5
        )
        let provider = CmpConsentProvider(userDefaults: defaults)

        #expect(provider.getConsent()?.vendorConsents == .of(Self.vendorAllowingId5))
    }

    private static func makeUserDefaults() -> UserDefaults {
        let suite = "io.id5.sdk.cmp.tests.\(UUID().uuidString)"
        // swiftlint:disable:next force_unwrapping
        return UserDefaults(suiteName: suite)!
    }

    // swiftlint:disable:next function_parameter_count
    private static func writePrefs(
        _ defaults: UserDefaults,
        gdprApplies: Int?,
        tcfString: String?,
        purposeConsents: String?,
        usPrivacy: String?,
        gppString: String?,
        gppSid: String?,
        vendorConsents: String? = nil,
        gppTcfEu2PurposeConsents: String? = nil,
        gppTcfEu2VendorConsents: String? = nil
    ) {
        if let gdprApplies {
            defaults.set(gdprApplies, forKey: "IABTCF_gdprApplies")
        }
        if let tcfString {
            defaults.set(tcfString, forKey: "IABTCF_TCString")
        }
        if let purposeConsents {
            defaults.set(purposeConsents, forKey: "IABTCF_PurposeConsents")
        }
        if let vendorConsents {
            defaults.set(vendorConsents, forKey: "IABTCF_VendorConsents")
        }
        if let usPrivacy {
            defaults.set(usPrivacy, forKey: "IABUSPrivacy_String")
        }
        if let gppString {
            defaults.set(gppString, forKey: "IABGPP_HDR_GppString")
        }
        if let gppSid {
            defaults.set(gppSid, forKey: "IABGPP_GppSID")
        }
        if let gppTcfEu2PurposeConsents {
            defaults.set(gppTcfEu2PurposeConsents, forKey: "IABGPP_TCFEU2_PurposeConsents")
        }
        if let gppTcfEu2VendorConsents {
            defaults.set(gppTcfEu2VendorConsents, forKey: "IABGPP_TCFEU2_VendorConsents")
        }
    }

    private static let vendorAllowingId5 = String(repeating: "0", count: 130) + "1"
    private static let vendorDenyingId5  = String(repeating: "1", count: 130) + "0"
}
