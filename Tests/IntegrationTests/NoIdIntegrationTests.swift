import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

@Suite("NoId integration", .serialized)
struct NoIdIntegrationTests {

    @Test("HTTP 204 maps to restricted")
    func shouldReturnRestrictedOnHttp204() async throws {
        let fixture = IntegrationTestFixture()
        fixture.fetch.stubResponse(status: 204)

        let reason = try await fixture.reInitAndAwaitNoId(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted
        )
        #expect(reason == .restricted)
    }

    @Test("server response with id5_consent=false maps to noConsent")
    func shouldReturnNoConsentWhenResponseDeniesConsent() async throws {
        let fixture = IntegrationTestFixture()
        var body = FetchResponseBody()
        body.id5Consent = false
        fixture.fetch.stubSuccess(body)

        let reason = try await fixture.reInitAndAwaitNoId(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted
        )
        #expect(reason == .noConsent)
    }

    @Test("writes NoId reason to cache and clears the id slot")
    func shouldSaveNoIdReasonToCache() async throws {
        let fixture = IntegrationTestFixture()
        fixture.fetch.stubResponse(status: 204)

        _ = try await fixture.reInitAndAwaitNoId(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted
        )

        let partner = IntegrationTestFixture.partnerId
        #expect(fixture.userDefaults.string(forKey: "no_id_reason_\(partner)") == NoIdReason.restricted.rawValue)
        #expect(fixture.userDefaults.double(forKey: "cache_timestamp_\(partner)") > 0)
        #expect(fixture.userDefaults.string(forKey: "consent_hash_\(partner)") != nil)
        #expect(fixture.userDefaults.data(forKey: "response_json_\(partner)") == nil)
    }

    @Test("serves cached restricted status on re-init without a new fetch")
    func shouldCacheRestrictedAndServeWithoutNewFetch() async throws {
        let fixture = IntegrationTestFixture()
        fixture.fetch.stubResponse(status: 204)
        _ = try await fixture.reInitAndAwaitNoId(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted
        )
        let requestsAfterFirst = fixture.fetch.requests.count

        let reason = try await fixture.reInitAndAwaitNoId(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted
        )

        #expect(reason == .restricted)
        #expect(fixture.fetch.requests.count == requestsAfterFirst)
    }

    @Test("HTTP 500 surfaces error and writes nothing to cache")
    func shouldReturnErrorOnHttp500() async throws {
        let fixture = IntegrationTestFixture()
        fixture.fetch.stubResponse(status: 500, body: "Internal Server Error")

        _ = try await fixture.reInitAndAwaitError(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted
        )

        let partner = IntegrationTestFixture.partnerId
        #expect(fixture.userDefaults.data(forKey: "response_json_\(partner)") == nil)
        #expect(fixture.userDefaults.string(forKey: "no_id_reason_\(partner)") == nil)
        #expect(fixture.userDefaults.double(forKey: "cache_timestamp_\(partner)") == 0)
    }
}
