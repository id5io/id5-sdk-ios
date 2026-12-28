import Foundation
import Testing
@testable import ID5SDKCore

/// Fetcher that fails the test immediately if invoked. Use when the test asserts
/// that no fetch should happen on the given pathway.
final class NeverCallAssertingFetcher: ID5IdFetcher {
    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        Issue.record("Fetcher must not be called in this test")
    }
}

/// Scripted fetcher — `whenCalled(thenReturn:)` queues the next return value.
/// Records last arguments so tests can verify what was passed in.
final class MockFetcher: ID5IdFetcher, @unchecked Sendable {
    private let lock = NSLock()
    private var scripted: Result<FetchResponse, Error>?
    private var _lastCachedId: ID5Id?
    private var _lastConsent: Consent?
    private var _lastNb: Int?
    private var _fetchCallCount = 0
    private var _holdCompletions = false
    private var _heldCompletions: [@Sendable (Result<FetchResponse, Error>) -> Void] = []

    func whenCalled(thenReturn result: Result<FetchResponse, Error>) {
        lock.lock(); defer { lock.unlock() }
        scripted = result
    }

    /// Capture completions instead of invoking them, simulating a fetch in flight. Reset by
    /// `releaseHeldCompletions()`.
    func holdCompletions() {
        lock.lock(); defer { lock.unlock() }
        _holdCompletions = true
    }

    /// Stop holding and invoke every captured completion with the scripted result.
    func releaseHeldCompletions() {
        lock.lock()
        _holdCompletions = false
        let held = _heldCompletions
        _heldCompletions = []
        let result = scripted ?? .failure(NoIdError.unknown)
        lock.unlock()
        for completion in held { completion(result) }
    }

    var fetchCallCount: Int { lock.lock(); defer { lock.unlock() }; return _fetchCallCount }
    var lastCachedId: ID5Id? { lock.lock(); defer { lock.unlock() }; return _lastCachedId }
    var lastConsent: Consent? { lock.lock(); defer { lock.unlock() }; return _lastConsent }
    var lastNb: Int? { lock.lock(); defer { lock.unlock() }; return _lastNb }

    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        lock.lock()
        _fetchCallCount += 1
        _lastCachedId = cachedId
        _lastConsent = consent
        _lastNb = nb
        if _holdCompletions {
            _heldCompletions.append(completion)
            lock.unlock()
            return
        }
        let result = scripted ?? .failure(NoIdError.unknown)
        lock.unlock()
        completion(result)
    }
}

/// In-memory recording fake for `ID5IdCache`. Records all calls + lets each test
/// stub return values.
///
/// No internal locking: cache calls always come from Provider's serial `workQueue`,
/// and tests inspect the recorded state only after `listener.waitForCallbacks()` —
/// the semaphore signal/wait gives happens-before across the test boundary.
final class RecordingCache: ID5IdCache, @unchecked Sendable {
    private var stubbedEntry: CacheEntry = .empty
    private var stubbedProvisionedCount: Int = 0
    private var countsMarks = false
    private(set) var savedIds: [(Consent, FetchResponse)] = []
    private(set) var savedNoIds: [(Consent, NoIdReason)] = []
    private(set) var clearCalls = 0
    private(set) var markCalls: [Consent] = []
    private(set) var getProvisionedCountCalls: [Consent] = []

    func stubEntry(_ entry: CacheEntry) {
        stubbedEntry = entry
    }
    func stubProvisionedCount(_ count: Int) {
        stubbedProvisionedCount = count
    }

    /// Makes `getProvisionedCount` add the recorded `markIdProvisioned` calls to the stubbed count.
    func countMarksAsProvisioned() {
        countsMarks = true
    }

    func getEntry(consent: Consent) -> CacheEntry {
        return stubbedEntry
    }
    func saveId(consent: Consent, response: FetchResponse) {
        savedIds.append((consent, response))
        // mirror a real cache: subsequent getEntry reads should see the saved id.
        stubbedEntry = .withId(
            id: ID5Id(from: response, isFromCache: true),
            consentHash: consent.digest(),
            stale: false,
            expired: false
        )
    }
    func saveNoId(consent: Consent, reason: NoIdReason) {
        savedNoIds.append((consent, reason))
        stubbedEntry = .withoutId(reason: reason, consentHash: consent.digest(), expired: false)
    }
    func clear() {
        clearCalls += 1
    }
    func getProvisionedCount(consent: Consent) -> Int {
        getProvisionedCountCalls.append(consent)
        return stubbedProvisionedCount + (countsMarks ? markCalls.count : 0)
    }
    func markIdProvisioned(consent: Consent) {
        markCalls.append(consent)
    }
}

/// Fetcher that records the call but never invokes its completion. Use to simulate a
/// fetch that hangs (e.g. for testing the provisioning timeout watchdog).
final class HangingFetcher: ID5IdFetcher, @unchecked Sendable {
    private let lock = NSLock()
    private var _fetchCallCount = 0

    var fetchCallCount: Int { lock.lock(); defer { lock.unlock() }; return _fetchCallCount }

    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        lock.lock(); _fetchCallCount += 1; lock.unlock()
        // intentionally never call completion
    }
}

/// Returns a fixed `Consent?` value on every call. `nil` simulates "CMP not ready yet".
final class ConstantConsentProvider: ConsentProvider {
    let consent: Consent?
    init(consent: Consent?) { self.consent = consent }
    func getConsent() -> Consent? { consent }
}
