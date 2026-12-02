import Testing
import Foundation
import TestHelpers
@testable import ID5SDKCore

@Suite("DefaultID5IdProvider — consent timing")
struct DefaultID5IdProviderConsentTimingTests {

    @Test("start with consent ready after polling delay → polls then fetches")
    func startPollsThenFetches() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let consentProvider = DelayedConsentProvider(nilCallsBeforeReady: 5, consent: consent)
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*polled")))

        let provider = makeProvider(
            consentProvider: consentProvider,
            fetcher: fetcher,
            consentTimeoutMs: 1000
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback(), "polling must complete and fetch must deliver within 1s")
        #expect(listener.ids.count == 1)
        #expect(listener.ids.first?.userId == "ID5*polled")
        #expect(consentProvider.callCount >= 6, "must poll more than nilCallsBeforeReady before consent arrives")
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.errors.isEmpty)
    }

    @Test("start with nil consent and timeout fires → delivers ConsentTimeoutError, no fetch")
    func startConsentTimeoutFires() {
        let consentProvider = ConstantConsentProvider(consent: nil)
        let fetcher = NeverCallAssertingFetcher()

        let provider = makeProvider(
            consentProvider: consentProvider,
            fetcher: fetcher,
            consentTimeoutMs: 100
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback(timeout: 1.0), "timeout must fire within 1s when consent never arrives")
        #expect(listener.errors.count == 1)
        let error = listener.errors.first as? ConsentTimeoutError
        #expect(error != nil, "delivered error must be ConsentTimeoutError")
        #expect(error?.timeoutMs == 100, "error must carry the configured timeoutMs")
        #expect(listener.ids.isEmpty)
        #expect(listener.noIds.isEmpty)
    }

    @Test("refreshNow with consent ready after polling delay → polls then fetches")
    func refreshPollsThenFetches() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let consentProvider = DelayedConsentProvider(nilCallsBeforeReady: 5, consent: consent)
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*polled")))

        let provider = makeProvider(
            consentProvider: consentProvider,
            fetcher: fetcher,
            consentTimeoutMs: 1000
        )
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback(), "polling must complete and fetch must deliver within 1s")
        #expect(listener.ids.first?.userId == "ID5*polled")
        #expect(consentProvider.callCount >= 6)
        #expect(fetcher.fetchCallCount == 1)
        #expect(listener.errors.isEmpty)
    }

    @Test("refreshNow with nil consent and timeout fires → delivers ConsentTimeoutError, no fetch")
    func refreshConsentTimeoutFires() {
        let consentProvider = ConstantConsentProvider(consent: nil)
        let fetcher = NeverCallAssertingFetcher()

        let provider = makeProvider(
            consentProvider: consentProvider,
            fetcher: fetcher,
            consentTimeoutMs: 100
        )
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.refreshNow()
        #expect(listener.waitForCallback(timeout: 1.0))
        #expect(listener.errors.count == 1)
        let error = listener.errors.first as? ConsentTimeoutError
        #expect(error?.timeoutMs == 100)
        #expect(listener.ids.isEmpty)
        #expect(listener.noIds.isEmpty)
    }

    @Test("provisioning watchdog fires when fetch never completes → ProvisioningTimeoutError")
    func provisioningTimeoutFires() {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let provider = makeProvider(
            consentProvider: ConstantConsentProvider(consent: consent),
            fetcher: HangingFetcher(),
            provisioningTimeoutMs: 100
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback(timeout: 1.0), "watchdog must fire within 1s")
        #expect(listener.errors.count == 1)
        let error = listener.errors.first as? ProvisioningTimeoutError
        #expect(error?.timeoutMs == 100)
        #expect(listener.ids.isEmpty)
        #expect(listener.noIds.isEmpty)
    }

    @Test("provisioning watchdog disabled when provisioningTimeoutMs=0 → no error")
    func provisioningTimeoutDisabled() {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let provider = makeProvider(
            consentProvider: ConstantConsentProvider(consent: consent),
            fetcher: HangingFetcher(),
            provisioningTimeoutMs: 0
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        // Give the watchdog time to fire if it were going to.
        Thread.sleep(forTimeInterval: 0.2)
        #expect(listener.errors.isEmpty)
        #expect(listener.ids.isEmpty)
    }

    @Test("successful deliver cancels the provisioning watchdog")
    func provisioningTimeoutCancelledByDeliver() throws {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(try makeFetchResponse(uid: "ID5*fast")))

        let provider = makeProvider(
            consentProvider: ConstantConsentProvider(consent: consent),
            fetcher: fetcher,
            provisioningTimeoutMs: 200
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)

        #expect(listener.waitForCallback(timeout: 1.0))
        #expect(listener.ids.count == 1)

        // Wait past the watchdog deadline to ensure it does not fire.
        Thread.sleep(forTimeInterval: 0.3)
        #expect(listener.errors.isEmpty)
    }

    @Test("stop cancels the provisioning watchdog")
    func provisioningTimeoutCancelledByStop() {
        let consent = Consent.ofRaw(tcfConsentString: "TC", purposeConsents: "1")
        let provider = makeProvider(
            consentProvider: ConstantConsentProvider(consent: consent),
            fetcher: HangingFetcher(),
            provisioningTimeoutMs: 100
        )
        let listener = CapturingListener()
        provider.start()
        provider.addListener(listener)
        provider.stop()

        Thread.sleep(forTimeInterval: 0.2)
        #expect(listener.errors.isEmpty)
    }

    private func makeProvider(
        consentProvider: any ConsentProvider,
        fetcher: any ID5IdFetcher,
        cache: any ID5IdCache = RecordingCache(),
        consentTimeoutMs: Int = 0,
        provisioningTimeoutMs: Int? = nil
    ) -> DefaultID5IdProvider {
        let cfg = ProviderConfig(
            partner: PartnerConfig(partnerId: 173),
            consentProvider: consentProvider,
            consentTimeoutMs: consentTimeoutMs,
            // Default: keep the provisioning watchdog far enough out that it does not
            // race with consent-timing assertions. Watchdog-specific tests pass their own.
            provisioningTimeoutMs: provisioningTimeoutMs ?? max(consentTimeoutMs * 100, 0)
        )
        return DefaultID5IdProvider(
            config: cfg,
            fetcher: fetcher,
            cache: cache,
            attStatusProvider: ConstantATTStatusProvider(status: .authorized)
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

private final class DelayedConsentProvider: ConsentProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var _callCount = 0
    private let nilCallsBeforeReady: Int
    private let consent: Consent?

    init(nilCallsBeforeReady: Int, consent: Consent?) {
        self.nilCallsBeforeReady = nilCallsBeforeReady
        self.consent = consent
    }

    var callCount: Int {
        lock.lock(); defer { lock.unlock() }
        return _callCount
    }

    func getConsent() -> Consent? {
        lock.lock(); defer { lock.unlock() }
        defer { _callCount += 1 }
        return _callCount >= nilCallsBeforeReady ? consent : nil
    }
}
