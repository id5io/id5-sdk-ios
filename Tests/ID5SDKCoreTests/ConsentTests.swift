import Testing
@testable import ID5SDKCore

@Suite("ConsentTests")
struct ConsentTests {

    // 131-char vendor bitstring with ID5 (vendor 131) at position 130 set.
    private static let vendorAllowingId5  = String(repeating: "0", count: 130) + "1"
    // 131-char vendor bitstring with every vendor except ID5 set.
    private static let vendorDenyingId5   = String(repeating: "1", count: 130) + "0"
    // Bitstring shorter than 131 chars — index 130 unreachable → undefined.
    private static let vendorTooShort     = String(repeating: "1", count: 100)

    // Row layout: (gdprApplies, gppSid, purpose, vendor, expected).
    // GDPR-effective true rows: Purpose 1 AND ID5 vendor (131) must both be
    // explicit '1'. GDPR-effective false rows: always allowed.

    @Test("canAccessDevice — GDPR-effective true requires Purpose 1 AND ID5 vendor",
          arguments: [
            // gdprApplies==true
            (true as Bool?, nil as String?, "1" as String?, vendorAllowingId5 as String?, true),
            (true as Bool?, nil as String?, "1" as String?, vendorDenyingId5 as String?, false),
            (true as Bool?, nil as String?, "1" as String?, nil as String?, false),
            (true as Bool?, nil as String?, "1" as String?, vendorTooShort as String?, false),
            (true as Bool?, nil as String?, "0" as String?, vendorAllowingId5 as String?, false),
            (true as Bool?, nil as String?, nil as String?, vendorAllowingId5 as String?, false),
            // gppSid contains "2" (TCFEU2)
            (nil as Bool?, "2" as String?, "1" as String?, vendorAllowingId5 as String?, true),
            (nil as Bool?, "2_8" as String?, "1" as String?, vendorAllowingId5 as String?, true),
            (nil as Bool?, "2" as String?, "1" as String?, vendorDenyingId5 as String?, false),
            (nil as Bool?, "2" as String?, "1" as String?, nil as String?, false),
            (nil as Bool?, "2" as String?, "0" as String?, vendorAllowingId5 as String?, false),
            (nil as Bool?, "2" as String?, nil as String?, vendorAllowingId5 as String?, false)
          ])
    func canAccessDeviceUnderGdpr(
        gdprApplies: Bool?,
        gppSid: String?,
        purposeConsents: String?,
        vendorConsents: String?,
        expected: Bool
    ) {
        let consent = Consent.ofRaw(
            gdprApplies: gdprApplies,
            purposeConsents: purposeConsents,
            vendorConsents: vendorConsents,
            gppSid: gppSid
        )
        #expect(consent.canAccessDevice() == expected)
    }

    @Test("canAccessDevice — outside GDPR always allows",
          arguments: [
            // Purpose 1 / vendor signals are not consulted.
            (false as Bool?, nil as String?, "0" as String?, vendorAllowingId5 as String?, true),
            (false as Bool?, nil as String?, "0" as String?, nil as String?, true),
            (nil as Bool?, nil as String?, "0" as String?, vendorAllowingId5 as String?, true),
            (nil as Bool?, "8" as String?, "0" as String?, vendorAllowingId5 as String?, true),
            (false as Bool?, nil as String?, "1" as String?, vendorDenyingId5 as String?, true),
            (false as Bool?, nil as String?, "1" as String?, nil as String?, true),
            (nil as Bool?, nil as String?, "1" as String?, nil as String?, true),
            (nil as Bool?, "8" as String?, "1" as String?, vendorDenyingId5 as String?, true),
            (false as Bool?, nil as String?, nil as String?, nil as String?, true),
            (nil as Bool?, nil as String?, nil as String?, vendorDenyingId5 as String?, true),
            (nil as Bool?, "8" as String?, "" as String?, nil as String?, true)
          ])
    func canAccessDeviceOutsideGdpr(
        gdprApplies: Bool?,
        gppSid: String?,
        purposeConsents: String?,
        vendorConsents: String?,
        expected: Bool
    ) {
        let consent = Consent.ofRaw(
            gdprApplies: gdprApplies,
            purposeConsents: purposeConsents,
            vendorConsents: vendorConsents,
            gppSid: gppSid
        )
        #expect(consent.canAccessDevice() == expected)
    }

    @Test("canAccessDevice — empty purposeConsents string treated as undefined",
          arguments: [
            (nil as Bool?, true),
            (true as Bool?, false),
            (false as Bool?, true)
          ])
    func canAccessDeviceEmptyPurposes(gdprApplies: Bool?, expected: Bool) {
        let consent = Consent.ofRaw(
            gdprApplies: gdprApplies,
            purposeConsents: "",
            vendorConsents: Self.vendorAllowingId5
        )
        #expect(consent.canAccessDevice() == expected)
    }

    @Test("digest produces stable SHA-256 for known input")
    func digestStable() {
        let consent = Consent.ofRaw(
            gdprApplies: true,
            tcfConsentString: "tcf",
            purposeConsents: "1",
            usPrivacyString: "1YNN",
            gppString: "gpp",
            gppSid: "2"
        )
        #expect(consent.digest() == "f18e75635d8049b34357e24a5b1b07f536bb735e8e445e1dca22689f09ebaddd")
    }

    @Test("digest differs when one field changes",
          arguments: [
            (
                "tcfConsentString",
                Consent.ofRaw(tcfConsentString: "tcf-A", purposeConsents: "1"),
                Consent.ofRaw(tcfConsentString: "tcf-B", purposeConsents: "1")
            ),
            (
                "purposeConsents",
                Consent.ofRaw(tcfConsentString: "tcf", purposeConsents: "1"),
                Consent.ofRaw(tcfConsentString: "tcf", purposeConsents: "0")
            ),
            (
                "vendorConsents",
                Consent.ofRaw(tcfConsentString: "tcf", purposeConsents: "1", vendorConsents: "1"),
                Consent.ofRaw(tcfConsentString: "tcf", purposeConsents: "1", vendorConsents: "0")
            ),
            (
                "gppString",
                Consent.ofRaw(gppString: "gpp-A"),
                Consent.ofRaw(gppString: "gpp-B")
            )
          ])
    func digestDiffersWhenOneFieldChanges(field: String, first: Consent, second: Consent) {
        #expect(first.digest() != second.digest())
    }

    @Test("digest produces stable SHA-256 for all-nil Consent")
    func digestAllNil() {
        let consent = Consent()
        #expect(consent.digest() == "4171664ed15600b12f19e54132679bd22fd49256c362bcb2efccbdfabb224a24")
    }
}
