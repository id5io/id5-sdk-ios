import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

@Suite("Basic integration", .serialized)
struct BasicIntegrationTests {

    struct Scenario: CustomStringConvertible {
        let name: String
        let partner: PartnerConfig
        let consent: ConsentData
        var description: String { name }
    }

    static let scenarios: [Scenario] = [
        Scenario(
            name: "GDPR not applicable, minimal config",
            partner: PartnerConfig(partnerId: 173, applicationId: "io.id5.sdk.test"),
            consent: .gdprNotApplicable
        ),
        Scenario(
            name: "GDPR consent granted, with hashed email",
            partner: PartnerConfig(
                partnerId: 173,
                applicationId: "io.id5.sdk.test",
                hashedEmail: HashedSignal.fromEmail("user@example.com")
            ),
            consent: .testGdprConsentGranted
        ),
        Scenario(
            name: "GDPR not applicable, hashed phone and puid",
            partner: PartnerConfig(
                partnerId: 200,
                applicationId: "com.other.app",
                hashedPhone: HashedSignal.fromPhone("+48123456789"),
                partnerUserId: "partner-user-42"
            ),
            consent: .gdprNotApplicable
        ),
        Scenario(
            name: "GPP consent, full signals",
            partner: PartnerConfig(
                partnerId: 173,
                applicationId: "io.id5.sdk.test",
                hashedEmail: HashedSignal.fromEmail("user@example.com"),
                hashedPhone: HashedSignal.fromPhone("+48123456789"),
                partnerUserId: "puid-99"
            ),
            consent: .testGppConsent
        ),
    ]

    @Test("provider fetches ID from server correctly and delivers id5id", arguments: scenarios)
    func providerDeliversIdAndSendsCorrectRequest(scenario: Scenario) async throws {
        let fixture = IntegrationTestFixture()

        var body = FetchResponseBody()
        body.universalUid = "test-uid-123"
        body.signature = "test-sig-abc"
        fixture.fetch.stubSuccess(body)

        let id = try await fixture.reInitAndAwaitId(
            fixture.configFor(scenario.partner),
            consent: scenario.consent
        )

        #expect(id.userId == "test-uid-123")
        #expect(id.signature == "test-sig-abc")

        let requests = fixture.fetch.requests
        try #require(requests.count == 1)
        let json = try #require(requests[0].bodyJSON())

        #expect(json["partner"] as? Int == scenario.partner.partnerId)
        #expect(json["appid"] as? String == scenario.partner.applicationId)
        #expect(json["origin"] as? String == "ios-sdk")
        #expect(json["hem"] as? String == scenario.partner.hashedEmail?.value)
        #expect(json["phone"] as? String == scenario.partner.hashedPhone?.value)
        #expect(json["puid"] as? String == scenario.partner.partnerUserId)

        #expect((json["gdpr"] as? Int) == scenario.consent.expectedGdprValue)
        #expect(json["gdpr_consent"] as? String == scenario.consent.tcString)
        #expect(json["gpp_string"] as? String == scenario.consent.gppString)
        #expect(json["gpp_sid"] as? String == scenario.consent.gppSid)
    }

    @Test("consent denying device access omits maid/idfv/att from the request")
    func deniedDeviceAccessOmitsDeviceSignals() async throws {
        let fixture = IntegrationTestFixture()

        var body = FetchResponseBody()
        body.universalUid = "test-uid-123"
        fixture.fetch.stubSuccess(body)

        // GDPR applies, Purpose 1 denied -> canAccessDevice() == false.
        _ = try await fixture.reInitAndAwaitId(
            fixture.defaultConfig(),
            consent: .gdprConsentDenied("CPtest-denied")
        )

        let json = try #require(fixture.fetch.requests.first?.bodyJSON())
        #expect(json["maid"] == nil)
        #expect(json["maid_type"] == nil)
        #expect(json["idfv"] == nil)
        #expect(json["att"] == nil)
    }
}
