import Testing
import Foundation
import TestHelpers
@testable import ID5SDKCore

@Suite("DefaultID5IdProvider — ATT timing")
struct DefaultID5IdProviderATTTimingTests {

    @Test("ATT already authorized at start → fetch immediately")
    func authorizedAtStartFetchesImmediately() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*att-auth")))
        let attStatusProvider = ConstantATTStatusProvider(status: .authorized)

        let provider = makeProvider(
            consent: consent,
            fetcher: fetcher,
            attStatusProvider: attStatusProvider
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.ids.first?.userId == "ID5*att-auth")
    }

    @Test("ATT denied at start → fetch immediately (server decides per consent)")
    func deniedAtStartFetchesImmediately() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*att-denied")))
        let attStatusProvider = ConstantATTStatusProvider(status: .denied)

        let provider = makeProvider(
            consent: consent,
            fetcher: fetcher,
            attStatusProvider: attStatusProvider
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.ids.first?.userId == "ID5*att-denied")
    }

    @Test("ATT notDetermined → authorized after polling → fetches once after transition")
    func notDeterminedThenAuthorizedPollsThenFetches() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*att-late-auth")))
        let attStatusProvider = DelayedATTStatusProvider(notDeterminedCallsBeforeFinal: 5, finalStatus: .authorized)

        let provider = makeProvider(
            consent: consent,
            fetcher: fetcher,
            attStatusProvider: attStatusProvider,
            attTimeoutMs: 1000
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback())
        #expect(attStatusProvider.callCount >= 6, "must poll past notDeterminedCallsBeforeFinal")
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.ids.first?.userId == "ID5*att-late-auth")
    }

    @Test("ATT notDetermined throughout, attTimeoutMs timeout fires → fetch proceeds")
    func notDeterminedTimeoutStillFetches() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*att-timeout")))
        // notDeterminedCallsBeforeFinal much larger than timeout-allowed polls
        let attStatusProvider = DelayedATTStatusProvider(
            notDeterminedCallsBeforeFinal: 10_000,
            finalStatus: .authorized
        )

        let provider = makeProvider(
            consent: consent,
            fetcher: fetcher,
            attStatusProvider: attStatusProvider,
            attTimeoutMs: 100
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback(timeout: 1.0))
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.ids.first?.userId == "ID5*att-timeout")
    }

    @Test("attTimeoutMs=0 + ATT notDetermined → wait forever, no fetch")
    func zeroMaxWaitWaitsForever() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = NeverCallAssertingFetcher()
        let attStatusProvider = DelayedATTStatusProvider(
            notDeterminedCallsBeforeFinal: 10_000,
            finalStatus: .authorized
        )

        let provider = makeProvider(
            consent: consent,
            fetcher: fetcher,
            attStatusProvider: attStatusProvider,
            attTimeoutMs: 0
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(!listener.waitForCallback(timeout: 0.5), "must not deliver while ATT is notDetermined")
        #expect(attStatusProvider.callCount >= 5, "must keep polling")
    }

    @Test("ATT notDetermined → denied after polling → fetches once after transition")
    func notDeterminedThenDeniedShortCircuits() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*att-late-denied")))
        let attStatusProvider = DelayedATTStatusProvider(notDeterminedCallsBeforeFinal: 3, finalStatus: .denied)

        let provider = makeProvider(
            consent: consent,
            fetcher: fetcher,
            attStatusProvider: attStatusProvider,
            attTimeoutMs: 1000
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback())
        #expect(attStatusProvider.callCount >= 4, "must reach the denied transition")
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.ids.first?.userId == "ID5*att-late-denied")
    }

    private func makeProvider(
        consent: Consent?,
        fetcher: any ID5IdFetcher,
        attStatusProvider: any ATTStatusProvider,
        attTimeoutMs: Int = 0,
        cache: any ID5IdCache = RecordingCache()
    ) -> DefaultID5IdProvider {
        let cfg = ProviderConfig(
            partner: PartnerConfig(partnerId: 173),
            consentProvider: ConstantConsentProvider(consent: consent),
            attTimeoutMs: attTimeoutMs
        )
        return DefaultID5IdProvider(
            config: cfg,
            fetcher: fetcher,
            cache: cache,
            attStatusProvider: attStatusProvider
        )
    }

    private func makeFetchResponse(uid: String) throws -> FetchResponse {
        let json = Data("""
        {
            "universal_uid": "\(uid)",
            "signature": "sig",
            "cache_control": { "max_age_sec": 3600 }
        }
        """.utf8)
        return try FetchResponse.parse(json, receivedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }
}

/// ATT status provider that returns `.notDetermined` for the first N `currentStatus()` calls
/// then transitions to the configured final status. Mirrors `DelayedConsentProvider`.
final class DelayedATTStatusProvider: ATTStatusProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var _callCount = 0
    private let notDeterminedCallsBeforeFinal: Int
    private let finalStatus: ATTStatus

    init(notDeterminedCallsBeforeFinal: Int, finalStatus: ATTStatus) {
        self.notDeterminedCallsBeforeFinal = notDeterminedCallsBeforeFinal
        self.finalStatus = finalStatus
    }

    var callCount: Int {
        lock.lock(); defer { lock.unlock() }
        return _callCount
    }

    func currentStatus() -> ATTStatus {
        lock.lock(); defer { lock.unlock() }
        defer { _callCount += 1 }
        return _callCount >= notDeterminedCallsBeforeFinal ? finalStatus : .notDetermined
    }
}
