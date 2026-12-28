import Testing
import Foundation
import TestHelpers
@testable import ID5SDKCore

@Suite("DefaultID5IdProvider — refreshNow")
struct DefaultID5IdProviderRefreshTests {

    private struct DummyError: Error {}

    @Test("refreshNow fetches and delivers ID5Id with isFromCache=false")
    func refreshDeliversFreshId() throws {
        let response = try makeId5FetchResponse(uid: "ID5*new")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(response))

        let provider = makeProvider(fetcher: fetcher)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(listener.ids.count == 1)
        #expect(listener.ids.first?.userId == "ID5*new")
        #expect(listener.ids.first?.isFromCache == false)
        #expect(fetcher.fetchCallCount == 1)
    }

    @Test("refreshNow propagates non-NoIdError as .error")
    func errorPropagated() throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .failure(DummyError()))

        let provider = makeProvider(fetcher: fetcher)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(listener.errors.count == 1)
        #expect(listener.errors.first is DummyError)
        #expect(listener.ids.isEmpty)
    }

    @Test("refreshNow maps NoIdError to .noId with matching reason",
          arguments: [
            (NoIdError.restricted, NoIdReason.restricted),
            (NoIdError.noConsent, NoIdReason.noConsent),
            (NoIdError.unknown, NoIdReason.unknown)
          ])
    func noIdErrorMapping(input: NoIdError, expected: NoIdReason) throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .failure(input))

        let provider = makeProvider(fetcher: fetcher)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(listener.noIds == [expected])
        #expect(listener.errors.isEmpty)
    }

    @Test("refreshNow forwards lastProvisioned as cachedId on subsequent refresh")
    func cachedIdForwarded() throws {
        let response1 = try makeId5FetchResponse(uid: "ID5*first")
        let response2 = try makeId5FetchResponse(uid: "ID5*second")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(response1))

        let provider = makeProvider(fetcher: fetcher)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())
        #expect(fetcher.lastCachedId == nil, "first refresh: no cache yet")

        fetcher.whenCalled(thenReturn: .success(response2))
        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(fetcher.lastCachedId?.userId == "ID5*first", "second refresh: passes previous as cache")
    }

    @Test("refreshNow on fetch success saves to cache and marks as provisioned")
    func successWritesToCache() throws {
        let response = try makeId5FetchResponse(uid: "ID5*cached")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(response))
        let cache = RecordingCache()
        let consent = Consent.ofRaw(tcfConsentString: "TC-A", purposeConsents: "1")

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(cache.savedIds.count == 1, "saveId must be called exactly once on success")
        #expect(cache.savedIds.first?.0.digest() == consent.digest())
        #expect(cache.savedIds.first?.1.universalUid == response.universalUid)
        #expect(cache.markCalls.count == 1, "markIdProvisioned must be called after deliver")
        #expect(cache.savedNoIds.isEmpty, "success path must not call saveNoId")
    }

    @Test("refreshNow on NoIdError saves the reason to cache")
    func noIdErrorWritesToCache() throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .failure(NoIdError.restricted))
        let cache = RecordingCache()
        let consent = Consent.ofRaw(tcfConsentString: "TC-A", purposeConsents: "1")

        let provider = makeProvider(fetcher: fetcher, cache: cache, consent: consent)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(cache.savedNoIds.count == 1, "saveNoId must be called on NoIdError")
        #expect(cache.savedNoIds.first?.0.digest() == consent.digest())
        #expect(cache.savedNoIds.first?.1 == .restricted)
        #expect(cache.savedIds.isEmpty, "noId path must not call saveId")
    }

    @Test("refreshNow on generic error does not touch the cache")
    func genericErrorSkipsCache() throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .failure(DummyError()))
        let cache = RecordingCache()

        let provider = makeProvider(fetcher: fetcher, cache: cache)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(cache.savedIds.isEmpty, "generic error must not call saveId")
        #expect(cache.savedNoIds.isEmpty, "generic error must not call saveNoId")
        #expect(cache.markCalls.isEmpty, "generic error must not mark as provisioned")
    }

    @Test("refreshNow pulls nb counter from cache and forwards to fetcher")
    func nbCounterFromCache() throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeId5FetchResponse()))
        let cache = RecordingCache()
        cache.stubProvisionedCount(7)

        let provider = makeProvider(fetcher: fetcher, cache: cache)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())

        #expect(fetcher.lastNb == 7, "fetcher must receive nb from cache.getProvisionedCount")
        #expect(cache.getProvisionedCountCalls.count == 1)
    }

    @Test("refreshNow while a fetch is in flight is dropped, not run concurrently")
    func refreshNowDuringInFlightIsDropped() throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeId5FetchResponse(uid: "ID5*x")))
        fetcher.holdCompletions()

        let workQueue = DispatchQueue(label: "test.provider.work")
        let provider = makeProvider(fetcher: fetcher, workQueue: workQueue)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow() // fetch #1 starts, completion held (in flight)
        provider.refreshNow() // in flight -> dropped
        provider.refreshNow() // repeated calls collapse to a no-op
        workQueue.sync {}

        #expect(fetcher.fetchCallCount == 1, "no second fetch may start while one is in flight")

        // Completing the first fetch delivers once; no deferred fetch fires afterwards.
        fetcher.releaseHeldCompletions()
        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)
    }

    @Test("reading recentId5Id counts a provision (nb) on every read")
    func recentIdReadCountsProvision() throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeId5FetchResponse(uid: "ID5*x")))
        let cache = RecordingCache()

        let workQueue = DispatchQueue(label: "test.provider.work")
        let provider = makeProvider(fetcher: fetcher, cache: cache, workQueue: workQueue)
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback())
        workQueue.sync {}
        let afterDelivery = cache.markCalls.count // delivery itself marks once

        _ = provider.recentId5Id // read #1 -> +1
        _ = provider.recentId5Id // read #2 -> +1
        workQueue.sync {} // reads are counted asynchronously

        #expect(cache.markCalls.count == afterDelivery + 2)
    }

    // swiftlint:disable:next function_body_length
    private func makeId5FetchResponse(uid: String = "ID5*test", maxAgeSec: Int = 3600) throws -> FetchResponse {
        let json = Data("""
        {
            "signature": "ID5_Av6Bb_IgWruNEn5NL0oXPId_XpQQrIhpcqhtDWIdPOTjWKhoVLB0L",
            "created_at": "2025-09-03T10:42:24.971937Z",
            "original_uid": "ID5*trUoa2N_pRvB86K94UbYv3rdjwkPUz-z7VFoHe_6psX__",
            "universal_uid": "\(uid)",
            "cache_control": { "max_age_sec": \(maxAgeSec) },
            "privacy": {
                "jurisdiction": "other",
                "id5_consent": true
            },
            "ext": {
                "linkType": 3
            },
            "ids": {
                "id5id": {
                    "eid": {
                        "source": "id5-sync.com",
                        "uids": [
                            {
                                "atype": 3,
                                "ext": {
                                    "linkType": 3,
                                    "pba": "Fhqkw5e7uf4ei8WEIXviXDGQnqqkVeEgVWijP20OAngDPxw=="
                                },
                                "id": "\(uid)"
                            }
                        ]
                    }
                },
                "euid": {
                    "eid": {
                        "source": "euid.eu",
                        "uids": [
                            {
                                "atype": 3,
                                "ext": { "provider": "id5-sync.com" },
                                "id": "E4AAAAezwMkyH6T4wJwiMRLR7C7I77M2VyI8q_pQSzPLdIsfffl86arrL3FKC4T"
                            }
                        ]
                    }
                },
                "id5-ttd": {
                    "eid": {
                        "inserter": "publisher-domain.com",
                        "matcher": "id5-sync.com",
                        "mm": 2,
                        "source": "adserver.org",
                        "uids": [
                            {
                                "atype": 1,
                                "ext": {
                                    "provider": "id5-sync.com",
                                    "rtipartner": "TDID"
                                },
                                "id": "09d89c84-2e59-4c80-9c80-09db5f901234"
                            }
                        ]
                    }
                }
            }
        }
        """.utf8)
        return try FetchResponse.parse(json, receivedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func makeProvider(
        fetcher: any ID5IdFetcher,
        cache: any ID5IdCache = RecordingCache(),
        consent: Consent? = Consent(),
        workQueue: DispatchQueue = DispatchQueue(label: "test.provider.work")
    ) -> DefaultID5IdProvider {
        let cfg = ProviderConfig(
            partner: PartnerConfig(partnerId: 173),
            consentProvider: ConstantConsentProvider(consent: consent)
        )
        return DefaultID5IdProvider(
            config: cfg,
            fetcher: fetcher,
            cache: cache,
            attStatusProvider: ConstantATTStatusProvider(status: .authorized),
            workQueue: workQueue
        )
    }
}
