import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

@Suite("Timeout integration", .serialized)
struct TimeoutIntegrationTests {

    @Test("ConsentTimeoutError when CMP never provides consent")
    func shouldFireConsentTimeoutWhenCmpNeverProvides() async throws {
        let fixture = IntegrationTestFixture()
        let config = fixture.configFor(
            fixture.defaultPartner(),
            consentTimeoutMs: 500,
            // Keep the watchdog far enough out so consent timeout fires first.
            provisioningTimeoutMs: 60_000
        )

        let listener = CapturingListener()
        ID5IdProviders.resetShared()
        let provider = ID5IdProviders.initializeShared(config)
        provider.addListener(listener)
        let error = try await listener.awaitError()

        let timeoutError = try #require(error as? ConsentTimeoutError)
        #expect(timeoutError.timeoutMs == 500)
        #expect(fixture.fetch.requests.isEmpty)
    }

    @Test("ProvisioningTimeoutError when fetch hangs past provisioningTimeoutMs")
    func shouldFireProvisioningTimeoutWhenFetchHangs() async throws {
        let fixture = IntegrationTestFixture()
        fixture.cmp.setConsent(.testGdprConsentGranted)
        // Stub a response that arrives well after the watchdog has already fired.
        fixture.fetch.stubDelayedSuccess(FetchResponseBody(), delayMs: 60_000)

        let config = fixture.configFor(
            fixture.defaultPartner(),
            consentTimeoutMs: 0,
            provisioningTimeoutMs: 500
        )

        let listener = CapturingListener()
        ID5IdProviders.resetShared()
        let provider = ID5IdProviders.initializeShared(config)
        provider.addListener(listener)
        let error = try await listener.awaitError()

        let timeoutError = try #require(error as? ProvisioningTimeoutError)
        #expect(timeoutError.timeoutMs == 500)
    }

    @Test("id delivered when consent arrives before timeout")
    func shouldDeliverIdWhenConsentArrivesBeforeTimeout() async throws {
        let fixture = IntegrationTestFixture()
        var body = FetchResponseBody()
        body.universalUid = "timeout-uid"
        fixture.fetch.stubSuccess(body)

        let config = fixture.configFor(
            fixture.defaultPartner(),
            consentTimeoutMs: 5_000,
            provisioningTimeoutMs: 5_000
        )

        let listener = CapturingListener()
        ID5IdProviders.resetShared()
        let provider = ID5IdProviders.initializeShared(config)
        provider.addListener(listener)

        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(200)) {
            fixture.cmp.setConsent(.testGdprConsentGranted)
        }

        let id = try await listener.awaitId()
        #expect(id.userId == "timeout-uid")
    }

}
