import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

@Suite("Cache integration", .serialized)
struct CacheIntegrationTests {

    @Test("serves cached id without a new fetch on second init")
    func shouldProvideCachedId5Id() async throws {
        let fixture = IntegrationTestFixture()
        var seed = FetchResponseBody()
        seed.universalUid = "cached-uid"
        seed.signature = "cached-sig"
        fixture.fetch.stubSuccess(seed)
        _ = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)
        let requestsBefore = fixture.fetch.requests.count

        let cached = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)

        #expect(cached.userId == "cached-uid")
        #expect(cached.signature == "cached-sig")
        #expect(cached.isFromCache == true)
        #expect(fixture.fetch.requests.count == requestsBefore)
    }

    @Test("serves cached id, then refreshes when TTL expired")
    func shouldRefreshWhenExpired() async throws {
        let fixture = IntegrationTestFixture()
        var cached = FetchResponseBody()
        cached.universalUid = "initial-uid"
        cached.signature = "initial-sig"
        cached.maxAgeSec = 1
        let expiredTs = Date().timeIntervalSince1970 - 2
        fixture.populateCache(
            partnerId: IntegrationTestFixture.partnerId,
            response: cached,
            timestamp: expiredTs,
            consent: .testGdprConsentGranted
        )
        var refreshed = FetchResponseBody()
        refreshed.universalUid = "refreshed-uid"
        refreshed.signature = "refreshed-sig"
        fixture.fetch.stubSuccess(refreshed)

        let delivered = try await fixture.reInitAndCollectIds(
            fixture.defaultConfig(),
            consent: .testGdprConsentGranted,
            count: 2
        )

        #expect(delivered[0].userId == "initial-uid")
        #expect(delivered[0].signature == "initial-sig")
        #expect(delivered[0].isFromCache == true)
        #expect(delivered[1].userId == "refreshed-uid")
        #expect(delivered[1].signature == "refreshed-sig")
        #expect(delivered[1].isFromCache == false)
        #expect(fixture.fetch.requests.count == 1)

        let body = try #require(fixture.fetch.requests[0].bodyJSON())
        #expect(body["signature"] as? String == "initial-sig")
    }

    @Test("serves cached id, then refreshes when consent changes")
    func shouldRefreshWhenConsentChanged() async throws {
        let fixture = IntegrationTestFixture()
        var initial = FetchResponseBody()
        initial.universalUid = "original-uid"
        initial.signature = "original-sig"
        fixture.fetch.stubSuccess(initial)
        _ = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)

        let changedConsent = ConsentData.gdprConsentGranted("CPyy_DIFFERENT_TC_STRING")
        var refreshed = FetchResponseBody()
        refreshed.universalUid = "consent-refreshed-uid"
        refreshed.signature = "consent-refreshed-sig"
        fixture.fetch.stubSuccess(refreshed)
        let requestsBefore = fixture.fetch.requests.count

        let delivered = try await fixture.reInitAndCollectIds(
            fixture.defaultConfig(),
            consent: changedConsent,
            count: 2
        )

        #expect(delivered[0].userId == "original-uid")
        #expect(delivered[0].signature == "original-sig")
        #expect(delivered[0].isFromCache == true)
        #expect(delivered[1].userId == "consent-refreshed-uid")
        #expect(delivered[1].signature == "consent-refreshed-sig")
        #expect(delivered[1].isFromCache == false)
        try #require(fixture.fetch.requests.count == requestsBefore + 1)

        let body = try #require(fixture.fetch.requests[requestsBefore].bodyJSON())
        #expect(body["signature"] as? String == "original-sig")
    }

    @Test("ignores cached id older than stale threshold")
    func shouldNotProvideStaleCachedId() async throws {
        let fixture = IntegrationTestFixture()
        var old = FetchResponseBody()
        old.universalUid = "old-uid"
        old.signature = "old-sig"
        let fifteenDaysAgo = Date().timeIntervalSince1970 - (15 * 24 * 60 * 60)
        fixture.populateCache(
            partnerId: IntegrationTestFixture.partnerId,
            response: old,
            timestamp: fifteenDaysAgo,
            consent: .testGdprConsentGranted
        )

        var fresh = FetchResponseBody()
        fresh.universalUid = "fresh-uid"
        fresh.signature = "fresh-sig"
        fixture.fetch.stubSuccess(fresh)

        let result = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)

        #expect(result.userId == "fresh-uid")
        #expect(result.isFromCache == false)
        #expect(fixture.fetch.requests.count == 1)
    }

    @Test("does not serve cached id when consent denied")
    func shouldNotProvideCachedId5IdWhenNoConsent() async throws {
        let fixture = IntegrationTestFixture()
        var seed = FetchResponseBody()
        seed.universalUid = "consented-uid"
        fixture.fetch.stubSuccess(seed)
        _ = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)

        let noConsent = ConsentData.gdprConsentDenied("CPxw_NO_CONSENT")
        var noConsentResponse = FetchResponseBody()
        noConsentResponse.id5Consent = false
        fixture.fetch.stubSuccess(noConsentResponse)

        let reason = try await fixture.reInitAndAwaitNoId(fixture.defaultConfig(), consent: noConsent)
        #expect(reason == .noConsent)
    }

    @Test("writes id to cache after a successful fetch")
    func shouldWriteIdToCacheWhenRefreshed() async throws {
        let fixture = IntegrationTestFixture()
        var body = FetchResponseBody()
        body.universalUid = "persisted-uid"
        body.signature = "persisted-sig"
        fixture.fetch.stubSuccess(body)

        _ = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)

        let key = "response_json_\(IntegrationTestFixture.partnerId)"
        let cached = fixture.userDefaults.data(forKey: key)
        let cachedString = cached.flatMap { String(data: $0, encoding: .utf8) }
        try #require(cachedString != nil)
        #expect(cachedString?.contains("persisted-uid") == true)
        #expect(cachedString?.contains("persisted-sig") == true)
        #expect(fixture.userDefaults.double(forKey: "cache_timestamp_\(IntegrationTestFixture.partnerId)") > 0)
        #expect(fixture.userDefaults.string(forKey: "consent_hash_\(IntegrationTestFixture.partnerId)") != nil)
    }
}
