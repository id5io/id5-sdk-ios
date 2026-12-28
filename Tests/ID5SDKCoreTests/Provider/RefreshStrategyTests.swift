import Foundation
import Testing
import TestHelpers
@testable import ID5SDKCore

@Suite("DefaultID5IdProvider — refresh strategy")
struct RefreshStrategyTests {

    @Test("scheduledAuto: after first deliver, second fetch fires at expiresAt")
    func scheduledAutoSchedulesSecondFetch() async throws {
        let fetcher = MockFetcher()
        // expiresAt in the past → asyncAfter fires immediately on the work queue.
        // Each follow-up fetch returns the same in-past response, so the schedule
        // keeps cascading — we stop() after observing the second delivery to halt it.
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*first", inPast: true)))
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(RefreshGates.unrestricted()))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        // First delivery from start, second from the scheduled refresh.
        #expect(listener.waitForCallbacks(2, timeout: 2.0))
        provider.stop()
        #expect(fetcher.fetchCallCount >= 2, "scheduled refresh must have fired at least once")
    }

    @Test("scheduledAuto: stop() cancels pending refresh")
    func scheduledAutoStopCancelsPending() async throws {
        let fetcher = MockFetcher()
        // expiresAt 60s ahead → timer is real-time-pending, not fired yet.
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*only", maxAgeSec: 60)))
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(RefreshGates.unrestricted()))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        #expect(listener.waitForCallback())
        provider.stop()
        // Wait 200ms — pending should have been cancelled, no extra fetch.
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(fetcher.fetchCallCount == 1)
    }

    @Test("scheduledAuto: refreshNow cancels pending and reschedules from new response")
    func scheduledAutoRefreshNowReschedules() async throws {
        let fetcher = MockFetcher()
        // 60s in future — pending refresh wouldn't fire on its own during the test window.
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*first", maxAgeSec: 60)))
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(RefreshGates.unrestricted()))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)

        provider.refreshNow()
        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 2, "refreshNow runs its own fetch")

        // Pending refresh is rescheduled at the new response's expiresAt (also +60s).
        // Within the test window no third fetch should fire.
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(fetcher.fetchCallCount == 2)
    }

    @Test("onStartOnly: no second fetch after the first one")
    func onStartOnlyNoFollowup() async throws {
        let fetcher = MockFetcher()
        // Past expiresAt: would have triggered scheduledAuto immediately if active.
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*only", inPast: true)))
        let provider = makeProvider(fetcher: fetcher, strategy: .onStartOnly)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        #expect(listener.waitForCallback())
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(fetcher.fetchCallCount == 1, "onStartOnly must not schedule a follow-up")
    }

    @Test("onIdAccess: recentId5Id read before expiry triggers no fetch")
    func onIdAccessFreshReadIsPure() async throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*fresh", maxAgeSec: 3600)))
        let provider = makeProvider(fetcher: fetcher, strategy: .onIdAccess)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)

        // Read repeatedly while id is fresh — no extra fetch.
        for _ in 0..<5 {
            _ = provider.recentId5Id
        }
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(fetcher.fetchCallCount == 1)
    }

    @Test("onIdAccess: recentId5Id read after expiry triggers async refresh")
    func onIdAccessStaleReadTriggersRefresh() async throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*stale", inPast: true)))
        let provider = makeProvider(fetcher: fetcher, strategy: .onIdAccess)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)

        // Read after expiresAt is in the past → triggers second fetch via getter side-effect.
        _ = provider.recentId5Id
        #expect(listener.waitForCallback(timeout: 1.0))
        #expect(fetcher.fetchCallCount == 2)
    }

    @Test("onIdAccess: the refresh triggered by a stale read reports that read in nb")
    func onIdAccessRefreshCountsTriggeringRead() async throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*stale", inPast: true)))
        let cache = RecordingCache()
        cache.countMarksAsProvisioned()
        let provider = makeProvider(fetcher: fetcher, strategy: .onIdAccess, cache: cache)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        #expect(fetcher.lastNb == 0)

        _ = provider.recentId5Id
        #expect(listener.waitForCallback(timeout: 1.0))

        #expect(fetcher.fetchCallCount == 2)
        #expect(fetcher.lastNb == 2, "nb must cover the delivery and the read that triggered the refresh")
    }

    @Test("onIdAccess: concurrent stale reads deduplicate via refreshInFlight")
    func onIdAccessDedupesInFlight() async throws {
        let fetcher = SlowMockFetcher(delayMs: 100)
        fetcher.script(.success(makeResponse(uid: "ID5*slow", inPast: true)))
        let provider = makeProvider(fetcher: fetcher, strategy: .onIdAccess)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback(timeout: 2.0))
        #expect(fetcher.callCount == 1)

        // Hammer recentId5Id while the first refresh is still in flight.
        for _ in 0..<10 {
            _ = provider.recentId5Id
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        // The 10 reads should have at most triggered ONE additional refresh (the
        // first one that bounced off the workQueue before any completion).
        // Subsequent reads see refreshInFlight=true and skip.
        #expect(fetcher.callCount <= 2, "dedup must collapse 10 concurrent stale reads")
    }

    @Test("scheduledAuto: stop() halts the cascade — no fetches after stop")
    func scheduledAutoStopHaltsCascade() async throws {
        let fetcher = MockFetcher()
        // inPast=true → expiresAt past → scheduled item fires immediately on each cycle.
        // Without a `stopped` gate, the cascade would keep firing fetches forever.
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*cascade", inPast: true)))
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(RefreshGates.unrestricted()))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())

        provider.stop()
        let countAtStop = fetcher.fetchCallCount
        // Allow scheduler enough time to fire any not-yet-gated items, plus a margin.
        try await Task.sleep(nanoseconds: 300_000_000)
        let extra = fetcher.fetchCallCount - countAtStop
        #expect(extra <= 1, "stop() must halt cascade (at most one in-flight may complete)")
    }

    @Test("onIdAccess: rate-limit suppresses retry-loop on persistent failure")
    func onIdAccessRateLimitsBurst() async throws {
        struct DummyError: Error {}
        let fetcher = SequencedFetcher()
        // First fetch succeeds with past-expiresAt → lastProvisioned set, becomes stale.
        // Subsequent fetches fail with a non-NoIdError → .error → lastProvisioned NOT cleared.
        fetcher.scriptNext(.success(makeResponse(uid: "ID5*stale", inPast: true)))
        fetcher.scriptDefault(.failure(DummyError()))
        let provider = makeProvider(fetcher: fetcher, strategy: .onIdAccess)
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        // Let the first kick-after-stale (from the implicit read in start path's deliver?)
        // settle; we measure the *additional* fetches caused by the burst below.
        try await Task.sleep(nanoseconds: 100_000_000)
        let baseline = fetcher.callCount

        for _ in 0..<100 {
            _ = provider.recentId5Id
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        let extra = fetcher.callCount - baseline
        // Within the rate-limit window (30s) at most one extra fetch may be triggered.
        #expect(extra <= 1, "rate-limit must collapse a 100-read burst to ≤1 fetch")
    }

    @Test("refreshNow always works, regardless of strategy")
    func refreshNowIgnoresStrategy() async throws {
        for strategy in [
            RefreshStrategy.onStartOnly,
            .scheduledAuto(RefreshGates.unrestricted()),
            .onIdAccess
        ] {
            let fetcher = MockFetcher()
            fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*x", maxAgeSec: 3600)))
            let provider = makeProvider(fetcher: fetcher, strategy: strategy)
            let listener = CapturingListener()
            provider.addListener(listener)
            provider.start()
            #expect(listener.waitForCallback())
            let initialCount = fetcher.fetchCallCount

            provider.refreshNow()
            #expect(listener.waitForCallback())
            #expect(
                fetcher.fetchCallCount == initialCount + 1,
                "refreshNow must trigger a fetch under \(strategy)"
            )
            provider.stop()
        }
    }

    @Test("scheduledAuto: gate blocked at start → no scheduled refresh")
    func gateBlockedNoSchedule() async throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*blocked", inPast: true)))
        let gate = ControllableRefreshGate()
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(gate))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        // First deliver from the initial fetch. Gate stays blocked → no scheduled second fetch.
        #expect(listener.waitForCallback())
        let countAfterFirst = fetcher.fetchCallCount
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(fetcher.fetchCallCount == countAfterFirst, "blocked gate must suppress scheduled refresh")
        provider.stop()
    }

    @Test("scheduledAuto: gate allowed after blocked → schedules pending refresh")
    func gateAllowedAfterBlockedSchedules() async throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*resume", inPast: true)))
        let gate = ControllableRefreshGate()
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(gate))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        let countBeforeAllow = fetcher.fetchCallCount

        gate.allow()
        // Past expiresAt → fires refreshNow immediately. Second deliver lands soon.
        #expect(listener.waitForCallback(timeout: 1.0))
        provider.stop()
        #expect(fetcher.fetchCallCount > countBeforeAllow, "allowed gate must trigger pending refresh")
    }

    @Test("scheduledAuto: gate blocked after schedule → cancels pending refresh")
    func gateBlockedCancelsPending() async throws {
        let fetcher = MockFetcher()
        // 60s ahead → real-time pending, not auto-firing.
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*future", maxAgeSec: 60)))
        let gate = ControllableRefreshGate()
        gate.preAllow = true
        let provider = makeProvider(fetcher: fetcher, strategy: .scheduledAuto(gate))
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()
        #expect(listener.waitForCallback())
        #expect(fetcher.fetchCallCount == 1)

        gate.block()
        try await Task.sleep(nanoseconds: 200_000_000)
        provider.stop()
        // Pending was cancelled — no extra fetch.
        #expect(fetcher.fetchCallCount == 1, "blocking the gate must cancel the pending refresh")
    }

    @Test("scheduledAuto: unrestricted gate behaves like always-allowed")
    func unrestrictedGateAllowsImmediately() async throws {
        let fetcher = MockFetcher()
        fetcher.whenCalled(thenReturn: .success(makeResponse(uid: "ID5*unrestricted", inPast: true)))
        let provider = makeProvider(
            fetcher: fetcher,
            strategy: .scheduledAuto(RefreshGates.unrestricted())
        )
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.start()

        #expect(listener.waitForCallbacks(2, timeout: 2.0), "unrestricted gate must allow scheduled refresh")
        provider.stop()
        #expect(fetcher.fetchCallCount >= 2)
    }

    private func makeResponse(
        uid: String = "ID5*test",
        maxAgeSec: Int = 3600,
        inPast: Bool = false
    ) -> FetchResponse {
        // `inPast` pins receivedAt 1h ago + maxAgeSec=1, so expiresAt = receivedAt+1s
        // which is firmly in the past. (maxAgeSec=0 would silently fall back to the
        // 2h default inside `FetchResponse.expiresAt` — must avoid.)
        let receivedAt: Date = inPast ? Date(timeIntervalSinceNow: -3600) : Date()
        let effectiveMaxAge = inPast ? 1 : maxAgeSec
        return FetchResponse(
            universalUid: uid,
            signature: "ID5+sig-\(uid)",
            cacheControl: CacheControl(maxAgeSec: effectiveMaxAge),
            eids: [:],
            createdAt: receivedAt,
            jurisdiction: nil,
            id5Consent: true,
            rawData: Data(),
            receivedAt: receivedAt
        )
    }

    private func makeProvider(
        fetcher: any ID5IdFetcher,
        strategy: RefreshStrategy,
        cache: any ID5IdCache = RecordingCache(),
        consent: Consent? = Consent()
    ) -> DefaultID5IdProvider {
        let cfg = ProviderConfig(
            partner: PartnerConfig(partnerId: 173),
            refreshStrategy: strategy,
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

/// Fetcher that returns scripted results in order: first call → `next` queue,
/// later calls → `defaultResult`. For tests where the *first* fetch must
/// succeed and follow-ups should reliably fail (or vice versa).
final class SequencedFetcher: ID5IdFetcher, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [Result<FetchResponse, Error>] = []
    private var fallback: Result<FetchResponse, Error> = .failure(NoIdError.unknown)
    private var _callCount = 0

    func scriptNext(_ result: Result<FetchResponse, Error>) {
        lock.lock(); defer { lock.unlock() }
        queue.append(result)
    }
    func scriptDefault(_ result: Result<FetchResponse, Error>) {
        lock.lock(); defer { lock.unlock() }
        fallback = result
    }
    var callCount: Int { lock.lock(); defer { lock.unlock() }; return _callCount }

    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        lock.lock()
        _callCount += 1
        let next = queue.isEmpty ? fallback : queue.removeFirst()
        lock.unlock()
        completion(next)
    }
}

/// `RefreshGate` whose allowed/blocked transitions are driven by the test.
/// Set `preAllow = true` before `provider.start()` to start in the allowed state;
/// otherwise the gate stays blocked until `allow()` is called.
final class ControllableRefreshGate: RefreshGate, @unchecked Sendable {
    private let lock = NSLock()
    private weak var listener: (any RefreshGateListener)?
    var preAllow: Bool = false

    func register(_ listener: any RefreshGateListener) {
        lock.lock()
        self.listener = listener
        let initiallyAllow = preAllow
        lock.unlock()
        if initiallyAllow {
            listener.onRefreshAllowed()
        } else {
            listener.onRefreshBlocked()
        }
    }

    func release() {
        lock.lock(); defer { lock.unlock() }
        listener = nil
    }

    func allow() {
        lock.lock()
        let listener = self.listener
        lock.unlock()
        listener?.onRefreshAllowed()
    }

    func block() {
        lock.lock()
        let listener = self.listener
        lock.unlock()
        listener?.onRefreshBlocked()
    }
}

/// Fetcher that delays the completion callback by `delayMs` to give onIdAccess
/// dedup tests a window where `refreshInFlight` is observably true.
final class SlowMockFetcher: ID5IdFetcher, @unchecked Sendable {
    private let lock = NSLock()
    private var scripted: Result<FetchResponse, Error>?
    private var _callCount = 0
    private let delayMs: Int

    init(delayMs: Int) { self.delayMs = delayMs }

    func script(_ result: Result<FetchResponse, Error>) {
        lock.lock(); defer { lock.unlock() }
        scripted = result
    }

    var callCount: Int { lock.lock(); defer { lock.unlock() }; return _callCount }

    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        lock.lock()
        _callCount += 1
        let result = scripted ?? .failure(NoIdError.unknown)
        lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(delayMs)) {
            completion(result)
        }
    }
}
