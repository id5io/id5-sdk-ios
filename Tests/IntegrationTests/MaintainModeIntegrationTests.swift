import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

@Suite("Maintain-mode (scheduled refresh)", .serialized)
struct MaintainModeIntegrationTests {

    @Test("fetches, then auto-refreshes once the TTL expires")
    func shouldAutoRefreshAfterTtlExpires() async throws {
        let fixture = IntegrationTestFixture()
        var first = FetchResponseBody()
        first.universalUid = "first-uid"
        first.signature = "first-sig"
        first.maxAgeSec = 1
        var second = FetchResponseBody()
        second.universalUid = "auto-refreshed-uid"
        second.signature = "auto-refreshed-sig"
        fixture.fetch.stubSuccessSequence(first, second)

        let config = fixture.configFor(
            fixture.defaultPartner(),
            refreshStrategy: .scheduledAuto(RefreshGates.unrestricted())
        )
        let (provider, listener) = fixture.reInitWithListener(config, consent: .testGdprConsentGranted)
        defer { provider.stop() }

        let delivered = try await listener.awaitIds(2)
        #expect(delivered[0].userId == "first-uid")
        #expect(delivered[0].isFromCache == false)
        #expect(delivered[1].userId == "auto-refreshed-uid")
        #expect(delivered[1].isFromCache == false)

        try #require(fixture.fetch.requests.count == 2)
        let refreshBody = try #require(fixture.fetch.requests[1].bodyJSON())
        #expect(refreshBody["signature"] as? String == "first-sig")

        let cached = fixture.userDefaults.data(forKey: "response_json_\(IntegrationTestFixture.partnerId)")
        let cachedString = cached.flatMap { String(data: $0, encoding: .utf8) }
        #expect(cachedString?.contains("auto-refreshed-uid") == true)
    }

    @Test("refreshNow triggers an immediate fetch")
    func shouldRefreshImmediatelyOnRefreshNow() async throws {
        let fixture = IntegrationTestFixture()
        var first = FetchResponseBody()
        first.universalUid = "initial-uid"
        first.signature = "initial-sig"
        var refreshed = FetchResponseBody()
        refreshed.universalUid = "force-refreshed-uid"
        refreshed.signature = "force-refreshed-sig"
        fixture.fetch.stubSuccessSequence(first, refreshed)

        let config = fixture.configFor(
            fixture.defaultPartner(),
            refreshStrategy: .scheduledAuto(RefreshGates.unrestricted())
        )
        let (provider, listener) = fixture.reInitWithListener(config, consent: .testGdprConsentGranted)
        defer { provider.stop() }

        _ = try await listener.awaitId()
        provider.refreshNow()
        let result = try await listener.awaitId()

        #expect(result.userId == "force-refreshed-uid")
        #expect(result.isFromCache == false)

        try #require(fixture.fetch.requests.count == 2)
        let body = try #require(fixture.fetch.requests[1].bodyJSON())
        #expect(body["signature"] as? String == "initial-sig")
    }

    @Test("gate blocked: scheduled refresh is suppressed until the gate releases")
    func shouldSuspendScheduledRefreshUntilGateAllows() async throws {
        let fixture = IntegrationTestFixture()
        var first = FetchResponseBody()
        first.universalUid = "blocked-first-uid"
        first.signature = "blocked-first-sig"
        // 1s TTL — the scheduled refresh would fire almost immediately if the gate allowed it.
        first.maxAgeSec = 1
        var second = FetchResponseBody()
        second.universalUid = "resumed-uid"
        second.signature = "resumed-sig"
        fixture.fetch.stubSuccessSequence(first, second)

        let gate = ControllableRefreshGate(preAllow: false)
        let config = fixture.configFor(
            fixture.defaultPartner(),
            refreshStrategy: .scheduledAuto(gate)
        )
        let (provider, listener) = fixture.reInitWithListener(config, consent: .testGdprConsentGranted)
        defer { provider.stop() }

        let initial = try await listener.awaitId()
        #expect(initial.userId == "blocked-first-uid")

        // TTL elapses but the gate is still blocked → no scheduled refresh fires.
        try await Task.sleep(nanoseconds: 1_500_000_000)
        #expect(fixture.fetch.requests.count == 1, "scheduled refresh must not fire while gate is blocked")

        // Release the gate; the deferred refresh runs.
        gate.allow()
        let resumed = try await listener.awaitId()
        #expect(resumed.userId == "resumed-uid")
        #expect(fixture.fetch.requests.count == 2)
    }
}
