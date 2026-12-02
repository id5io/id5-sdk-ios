import Testing
import Foundation
import TestHelpers
@testable import ID5SDKCore

@Suite("DefaultID5IdProvider — cache on init")
struct DefaultID5IdProviderCacheReadTests {

    @Test("start with fresh .withId in cache → serve from cache, no fetch")
    func freshIdServedOnStart() {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let id = makeCachedId(uid: "ID5*cached")
        let cache = RecordingCache()
        cache.stubEntry(.withId(id: id, consentHash: consent.digest(), stale: false, expired: false))
        let fetcher = NeverCallAssertingFetcher()

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallbacks(), "cache read on start should have delivered")
        #expect(listener.ids.count == 1)
        #expect(listener.ids.first?.userId == "ID5*cached")
        #expect(listener.ids.first?.isFromCache == true)
        #expect(cache.markCalls.count == 1, "mark must bump after cache-served deliver")
    }

    @Test("start with fresh .withoutId in cache → serve .noId, no fetch")
    func freshNoIdServedOnStart() {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let cache = RecordingCache()
        cache.stubEntry(.withoutId(reason: .restricted, consentHash: consent.digest(), expired: false))
        let fetcher = NeverCallAssertingFetcher()

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallbacks())
        #expect(listener.noIds == [.restricted])
        #expect(cache.markCalls.isEmpty, "noId served must not bump provisioned count")
    }

    @Test("start with empty cache → triggers fetch (ASAP delivery)")
    func emptyCacheTriggersFetchOnStart() throws {
        let cache = RecordingCache() // default stub is .empty
        let fetcher = MockFetcher()
        let response = try makeId5FetchResponse(uid: "ID5*fetched")
        fetcher.whenCalled(thenReturn: .success(response))

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: Consent())
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallbacks(), "empty cache + start must trigger a fetch")
        #expect(listener.ids.first?.userId == "ID5*fetched")
        #expect(listener.ids.first?.isFromCache == false)
        #expect(fetcher.fetchCallCount == 1)
    }

    @Test("start with expired but not stale .withId → serves cache AND fetches in background")
    func expiredNotStaleIdServesAndFetches() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let id = makeCachedId(uid: "ID5*expired")
        let cache = RecordingCache()
        cache.stubEntry(.withId(id: id, consentHash: consent.digest(), stale: false, expired: true))
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeId5FetchResponse(uid: "ID5*fresh")))

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        #expect(listener.waitForCallbacks(2), "cache-served expired + fresh from refresh")
        #expect(fetcher.fetchCallCount == 1, "expired entry must trigger a refresh")
        #expect(
            listener.ids.contains { $0.userId == "ID5*expired" },
            "expired cached ID is still served (signature stays valid)"
        )
        #expect(
            listener.ids.contains { $0.userId == "ID5*fresh" },
            "refresh result delivered after"
        )
    }

    @Test("start with stale .withId → does not serve cache, only fetches")
    func staleCacheOnlyFetchesOnStart() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let staleId = makeCachedId(uid: "ID5*stale")
        let cache = RecordingCache()
        cache.stubEntry(.withId(id: staleId, consentHash: consent.digest(), stale: true, expired: true))
        let fetcher = MockFetcher()
        let freshResponse = try makeId5FetchResponse(uid: "ID5*fresh")
        fetcher.whenCalled(thenReturn: .success(freshResponse))

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallbacks())
        #expect(fetcher.fetchCallCount == 1, "stale entry must trigger a fetch")
        #expect(listener.ids.allSatisfy { $0.userId == "ID5*fresh" }, "only fresh ID delivered, never stale")
        #expect(!listener.ids.contains { $0.userId == "ID5*stale" }, "stale ID must not be served")
        #expect(
            fetcher.lastCachedId?.userId == "ID5*stale",
            "stale ID must still be forwarded to fetcher for signature continuity"
        )
    }

    @Test("start with fresh .withId + consent mismatch → still serves cache, then fetches")
    func freshIdWithConsentMismatchIsStillServed() throws {
        // .withId is a positive artifact; consent mismatch alone does not suppress serving.
        let savedConsent = Consent.ofRaw(tcfConsentString: "OLD", purposeConsents: "1")
        let currentConsent = Consent.ofRaw(tcfConsentString: "NEW", purposeConsents: "1")
        let id = makeCachedId(uid: "ID5*old-consent")
        let cache = RecordingCache()
        cache.stubEntry(.withId(id: id, consentHash: savedConsent.digest(), stale: false, expired: false))
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeId5FetchResponse(uid: "ID5*fresh")))

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: currentConsent)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        #expect(listener.waitForCallbacks(2), "cache-served old-consent + fresh from refresh")
        #expect(fetcher.fetchCallCount == 1, "consent mismatch must still trigger a fetch")
        #expect(
            listener.ids.contains { $0.userId == "ID5*old-consent" },
            "cached ID is served despite consent mismatch"
        )
        #expect(
            listener.ids.contains { $0.userId == "ID5*fresh" },
            "refresh result delivered after"
        )
    }

    @Test("start with fresh .withoutId + consent mismatch → DOES NOT serve, only fetches")
    func freshNoIdWithConsentMismatchIsNotServed() throws {
        // noId is consent-derived; mismatch invalidates the cached reason.
        let savedConsent = Consent.ofRaw(tcfConsentString: "OLD", purposeConsents: "1")
        let currentConsent = Consent.ofRaw(tcfConsentString: "NEW", purposeConsents: "1")
        let cache = RecordingCache()
        cache.stubEntry(.withoutId(reason: .restricted, consentHash: savedConsent.digest(), expired: false))
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeId5FetchResponse(uid: "ID5*fresh")))

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: currentConsent)
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallbacks())
        #expect(fetcher.fetchCallCount == 1, "consent mismatch must trigger a fetch")
        #expect(listener.noIds.isEmpty, "cached noId must NOT be served under consent mismatch")
    }

    @Test("start with stale .withoutId → DOES NOT serve cached noId, only fetches")
    func staleNoIdOnlyFetchesOnStart() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let cache = RecordingCache()
        cache.stubEntry(.withoutId(reason: .restricted, consentHash: consent.digest(), expired: true))
        let fetcher = MockFetcher()
        let freshResponse = try makeId5FetchResponse(uid: "ID5*fresh")
        fetcher.whenCalled(thenReturn: .success(freshResponse))

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallbacks())
        #expect(fetcher.fetchCallCount == 1, "stale noId must trigger a fetch")
        #expect(listener.noIds.isEmpty, "stale cached noId must NOT be served — we're about to refresh")
        #expect(listener.ids.contains { $0.userId == "ID5*fresh" }, "only the fresh fetched ID is delivered")
    }

    @Test("start with nil consent → silent wait, no cache read, no fetch")
    func noConsentWaitsOnStart() {
        let cache = RecordingCache()
        cache.stubEntry(.withId(id: makeCachedId(), consentHash: "any", stale: false, expired: false))
        let provider = makeProvider(fetcher: NeverCallAssertingFetcher(), cache: cache, consent: nil)
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(!listener.waitForCallbacks(timeout: 0.2), "nil consent: start must wait silently")
    }

    private func makeCachedId(uid: String = "ID5*x") -> ID5Id {
        return ID5Id(
            userId: uid,
            signature: "sig",
            isFromCache: true,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: Date(timeIntervalSince1970: 1_700_003_600),
            eids: [:]
        )
    }

    private func makeId5FetchResponse(uid: String) throws -> FetchResponse {
        let json = Data("""
        {
            "universal_uid": "\(uid)",
            "signature": "sig",
            "cache_control": { "max_age_sec": 3600 }
        }
        """.utf8)
        return try FetchResponse.parse(json, receivedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func makeProvider(
        fetcher: any ID5IdFetcher,
        cache: any ID5IdCache,
        consent: Consent?
    ) -> DefaultID5IdProvider {
        let cfg = ProviderConfig(
            partner: PartnerConfig(partnerId: 173),
            consentProvider: ConstantConsentProvider(consent: consent)
        )
        return DefaultID5IdProvider(
            config: cfg,
            fetcher: fetcher,
            cache: cache,
            attStatusProvider: ConstantATTStatusProvider(status: .authorized)
        )
    }
}
