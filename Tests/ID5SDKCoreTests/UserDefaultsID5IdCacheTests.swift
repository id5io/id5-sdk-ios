import Foundation
import Testing
@testable import ID5SDKCore

@Suite("UserDefaultsID5IdCacheTests")
// swiftlint:disable:next type_body_length
struct UserDefaultsID5IdCacheTests {

    private static let responseJson = Data("""
    {
        "universal_uid": "ID5*abc123",
        "signature": "ID5+sig",
        "cache_control": { "max_age_sec": 3600 },
        "created_at": "2024-01-15T10:40:29Z",
        "privacy": { "jurisdiction": "GDPR", "id5_consent": true },
        "ids": {
            "id5id": { "source": "id5-sync.com", "uids": [{ "id": "u1" }] }
        }
    }
    """.utf8)

    private static let altResponseJson = Data("""
    {
        "universal_uid": "ID5*xyz789",
        "signature": "ID5+sig-alt",
        "cache_control": { "max_age_sec": 3600 }
    }
    """.utf8)

    private static let referenceTime = Date(timeIntervalSince1970: 1_700_000_000)

    /// 131-char vendor bitstring with ID5 (vendor 131) set; every other vendor zero.
    private static let vendorAllowingId5 = String(repeating: "0", count: 130) + "1"

    private static let consentGranted = Consent.ofRaw(
        gdprApplies: true,
        tcfConsentString: "CONSENT-A",
        purposeConsents: "111111111",
        vendorConsents: vendorAllowingId5
    )

    private static let consentDifferent = Consent.ofRaw(
        gdprApplies: true,
        tcfConsentString: "CONSENT-B",
        purposeConsents: "111111111",
        vendorConsents: vendorAllowingId5
    )

    private static let consentNoAccess = Consent.ofRaw(
        gdprApplies: true,
        tcfConsentString: "CONSENT-A",
        purposeConsents: "000000000"
    )

    @Test("empty cache → .empty")
    func emptyCacheReturnsEmpty() {
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )

        let entry = cache.getEntry(consent: Self.consentGranted)

        guard case .empty = entry else {
            Issue.record("expected .empty, got \(entry)")
            return
        }
    }

    @Test("saveId then getEntry → .withId with deserialized fields")
    func saveAndReadRoundTrip() throws {
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        let savedResponse = try Self.parseResponse()

        cache.saveId(consent: Self.consentGranted, response: savedResponse)
        let entry = cache.getEntry(consent: Self.consentGranted)

        guard case .withId(let id, let consentHash, let stale, let expired) = entry else {
            Issue.record("expected .withId, got \(entry)")
            return
        }
        #expect(id.userId == savedResponse.universalUid)
        #expect(id.signature == savedResponse.signature)
        #expect(id.expiresAt == savedResponse.expiresAt)
        #expect(id.eids == savedResponse.eids)
        #expect(!savedResponse.eids.isEmpty, "fixture must contain at least one eid to make the check meaningful")
        #expect(id.isFromCache == true)
        #expect(consentHash == Self.consentGranted.digest())
        #expect(stale == false, "fresh entry must not be stale")
        #expect(expired == false, "fresh entry must not be expired")
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == false)
    }

    @Test("expired beyond 90-day hard cap → .empty and UserDefaults cleared")
    func expiredEntryIsCleared() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let clock = FakeClock(Self.referenceTime)
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: clock
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())
        #expect(!Self.suiteContents(defaults, suite: suite).isEmpty, "precondition: saveId wrote keys")

        clock.advance(by: UserDefaultsID5IdCache.expiryDuration + 1)

        let entry = cache.getEntry(consent: Self.consentGranted)
        guard case .empty = entry else {
            Issue.record("expected .empty after expiry, got \(entry)")
            return
        }
        #expect(Self.suiteContents(defaults, suite: suite).isEmpty, "expired getEntry must wipe all keys")
    }

    @Test("entry past 14-day stale threshold → returned with stale=true and requiresRefresh=true")
    func staleEntryServedWithRefreshFlag() throws {
        let clock = FakeClock(Self.referenceTime)
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: clock
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())

        clock.advance(by: UserDefaultsID5IdCache.staleThreshold + 1)

        let entry = cache.getEntry(consent: Self.consentGranted)
        guard case .withId(_, _, let stale, _) = entry else {
            Issue.record("expected .withId past stale threshold (entry still served), got \(entry)")
            return
        }
        #expect(stale == true)
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == true)
    }

    @Test("entry past server expiresAt but under 14-day stale → stale=false, expired=true")
    func entryExpiredButNotStale() throws {
        let clock = FakeClock(Self.referenceTime)
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: clock
        )
        // fixture max_age_sec = 3600 (1h) → entry expires 1h after receivedAt
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())

        clock.advance(by: UserDefaultsID5IdCache.staleThreshold - 1)

        let entry = cache.getEntry(consent: Self.consentGranted)
        guard case .withId(_, _, let stale, let expired) = entry else {
            Issue.record("expected .withId, got \(entry)")
            return
        }
        #expect(stale == false, "under 14-day threshold")
        #expect(expired == true, "past max_age_sec (1h)")
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == true, "expired alone triggers refresh")
    }

    @Test("entry within server expiresAt → stale=false, expired=false, requiresRefresh=false")
    func freshEntryNotExpired() throws {
        let clock = FakeClock(Self.referenceTime)
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: clock
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())

        // stay well under both max_age_sec (1h) and staleThreshold (14d)
        clock.advance(by: 60)

        let entry = cache.getEntry(consent: Self.consentGranted)
        guard case .withId(_, _, let stale, let expired) = entry else {
            Issue.record("expected .withId, got \(entry)")
            return
        }
        #expect(stale == false)
        #expect(expired == false)
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == false)
    }

    @Test("different consent → entry still returned but requiresRefresh is true")
    func consentMismatchRequiresRefresh() throws {
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())

        let entry = cache.getEntry(consent: Self.consentDifferent)
        guard case .withId = entry else {
            Issue.record("expected .withId on consent mismatch (cache is dumb storage), got \(entry)")
            return
        }
        #expect(entry.requiresRefresh(consent: Self.consentDifferent) == true)
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == false)
    }

    @Test("saveId with no-access consent on empty storage → nothing written")
    func saveIdNoAccessOnEmptyWritesNothing() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )

        cache.saveId(consent: Self.consentNoAccess, response: try Self.parseResponse())

        #expect(
            Self.suiteContents(defaults, suite: suite).isEmpty,
            "saveId must refuse to write under no-access consent"
        )
    }

    @Test("saveId with no-access consent wipes previously saved entry")
    func saveIdNoAccessClearsPriorEntry() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())
        #expect(!Self.suiteContents(defaults, suite: suite).isEmpty, "precondition: prior saveId wrote keys")

        cache.saveId(consent: Self.consentNoAccess, response: try Self.parseResponse())

        #expect(Self.suiteContents(defaults, suite: suite).isEmpty, "saveId under no-access must clear prior entry")
    }

    @Test("consent without device access → UserDefaults cleared, .empty")
    func noDeviceAccessClearsCache() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())
        #expect(!Self.suiteContents(defaults, suite: suite).isEmpty, "precondition: saveId wrote keys")

        let entry = cache.getEntry(consent: Self.consentNoAccess)
        guard case .empty = entry else {
            Issue.record("expected .empty for no-access consent, got \(entry)")
            return
        }
        #expect(Self.suiteContents(defaults, suite: suite).isEmpty, "no-access getEntry must wipe all keys")
    }

    @Test("response present but consent hash missing (broken state) → .empty and cleared")
    func brokenStateMissingConsentIsCleared() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        // simulate unconsistent/invalid entry state
        defaults.set(Self.responseJson, forKey: "response_json_173")
        defaults.set(Self.referenceTime.timeIntervalSince1970, forKey: "cache_timestamp_173")

        let entry = cache.getEntry(consent: Self.consentGranted)

        guard case .empty = entry else {
            Issue.record("expected .empty for broken state, got \(entry)")
            return
        }
        #expect(Self.suiteContents(defaults, suite: suite).isEmpty, "broken state must trigger clear")
    }

    @Test("two partners share one UserDefaults without key collision")
    func partnerKeyIsolation() throws {
        let (defaults, _) = Self.makeUserDefaults()
        let cacheA = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(id: 1),
            clock: FakeClock(Self.referenceTime)
        )
        let cacheB = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(id: 2),
            clock: FakeClock(Self.referenceTime)
        )

        let responseA = try Self.parseResponse()
        let responseB = try Self.parseResponse(Self.altResponseJson)
        cacheA.saveId(consent: Self.consentGranted, response: responseA)
        cacheB.saveId(consent: Self.consentGranted, response: responseB)

        guard case .withId(let idA, _, _, _) = cacheA.getEntry(consent: Self.consentGranted) else {
            Issue.record("partner A: expected .withId")
            return
        }
        guard case .withId(let idB, _, _, _) = cacheB.getEntry(consent: Self.consentGranted) else {
            Issue.record("partner B: expected .withId")
            return
        }
        #expect(idA.userId == responseA.universalUid)
        #expect(idB.userId == responseB.universalUid)
    }

    @Test("markIdProvisioned increments counter; saveId resets to 0")
    func provisionedCounter() throws {
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())

        #expect(cache.getProvisionedCount(consent: Self.consentGranted) == 0)

        cache.markIdProvisioned(consent: Self.consentGranted)
        cache.markIdProvisioned(consent: Self.consentGranted)
        cache.markIdProvisioned(consent: Self.consentGranted)
        #expect(cache.getProvisionedCount(consent: Self.consentGranted) == 3)

        // fresh save resets the counter
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())
        #expect(cache.getProvisionedCount(consent: Self.consentGranted) == 0)
    }

    @Test("saveNoId then getEntry → .withoutId with reason + consent hash, expired=false")
    func saveNoIdRoundTrip() {
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )

        cache.saveNoId(consent: Self.consentGranted, reason: .noConsent)
        let entry = cache.getEntry(consent: Self.consentGranted)

        guard case .withoutId(let reason, let consentHash, let expired) = entry else {
            Issue.record("expected .withoutId, got \(entry)")
            return
        }
        #expect(reason == .noConsent)
        #expect(consentHash == Self.consentGranted.digest())
        #expect(expired == false)
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == false)
    }

    @Test("noId past 2h → expired=true, requiresRefresh=true")
    func noIdPastTwoHoursIsExpired() {
        let clock = FakeClock(Self.referenceTime)
        let cache = UserDefaultsID5IdCache(
            userDefaults: Self.makeUserDefaults().defaults,
            partner: Self.makePartner(),
            clock: clock
        )
        cache.saveNoId(consent: Self.consentGranted, reason: .restricted)

        clock.advance(by: UserDefaultsID5IdCache.noIdDuration + 1)

        let entry = cache.getEntry(consent: Self.consentGranted)
        guard case .withoutId(_, _, let expired) = entry else {
            Issue.record("expected .withoutId past 2h (entry still returned), got \(entry)")
            return
        }
        #expect(expired == true)
        #expect(entry.requiresRefresh(consent: Self.consentGranted) == true)
    }

    @Test("saveId after saveNoId wipes the no-id reason key (mutual exclusion)")
    func saveIdClearsPriorNoId() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveNoId(consent: Self.consentGranted, reason: .noConsent)
        #expect(Self.suiteContents(defaults, suite: suite)["no_id_reason_173"] != nil, "precondition")

        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())

        #expect(
            Self.suiteContents(defaults, suite: suite)["no_id_reason_173"] == nil,
            "saveId must clear prior no-id reason"
        )
        guard case .withId = cache.getEntry(consent: Self.consentGranted) else {
            Issue.record("expected .withId after saveId override")
            return
        }
    }

    @Test("saveNoId after saveId wipes the response key (mutual exclusion)")
    func saveNoIdClearsPriorId() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())
        #expect(Self.suiteContents(defaults, suite: suite)["response_json_173"] != nil, "precondition")

        cache.saveNoId(consent: Self.consentGranted, reason: .noConsent)

        #expect(
            Self.suiteContents(defaults, suite: suite)["response_json_173"] == nil,
            "saveNoId must clear prior response"
        )
        guard case .withoutId = cache.getEntry(consent: Self.consentGranted) else {
            Issue.record("expected .withoutId after saveNoId override")
            return
        }
    }

    @Test("saveNoId with no-access consent → nothing written, prior entries wiped")
    func saveNoIdNoAccessClearsAll() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: FakeClock(Self.referenceTime)
        )
        cache.saveId(consent: Self.consentGranted, response: try Self.parseResponse())
        #expect(!Self.suiteContents(defaults, suite: suite).isEmpty, "precondition: prior saveId wrote keys")

        cache.saveNoId(consent: Self.consentNoAccess, reason: .noConsent)

        #expect(
            Self.suiteContents(defaults, suite: suite).isEmpty,
            "saveNoId under no-access must refuse to write and clear prior entries"
        )
    }

    @Test("noId past 90-day hard cap → .empty and cleared")
    func noIdPastHardCapIsCleared() throws {
        let (defaults, suite) = Self.makeUserDefaults()
        let clock = FakeClock(Self.referenceTime)
        let cache = UserDefaultsID5IdCache(
            userDefaults: defaults,
            partner: Self.makePartner(),
            clock: clock
        )
        cache.saveNoId(consent: Self.consentGranted, reason: .noConsent)

        clock.advance(by: UserDefaultsID5IdCache.expiryDuration + 1)

        let entry = cache.getEntry(consent: Self.consentGranted)
        guard case .empty = entry else {
            Issue.record("expected .empty past hard cap, got \(entry)")
            return
        }
        #expect(Self.suiteContents(defaults, suite: suite).isEmpty, "hard expiry must wipe noId keys too")
    }

    private final class FakeClock: Clock, @unchecked Sendable {
        var current: Date
        init(_ initial: Date) { self.current = initial }
        func now() -> Date { current }
        func advance(by seconds: TimeInterval) { current = current.addingTimeInterval(seconds) }
    }

    private static func suiteContents(_ defaults: UserDefaults, suite: String) -> [String: Any] {
        return defaults.persistentDomain(forName: suite) ?? [:]
    }

    private static func makeUserDefaults() -> (defaults: UserDefaults, suite: String) {
        // Unique suite per test — swift-testing runs tests in parallel, a shared
        // suite name would race between concurrent reads/writes/clears.
        let suite = "io.id5.sdk.cache.tests.\(UUID().uuidString)"
        // swiftlint:disable:next force_unwrapping
        return (UserDefaults(suiteName: suite)!, suite)
    }

    private static func makePartner(id: Int = 173) -> PartnerConfig {
        PartnerConfig(partnerId: id)
    }

    private static func parseResponse(
        _ json: Data = responseJson,
        receivedAt: Date = referenceTime
    ) throws -> FetchResponse {
        try FetchResponse.parse(json, receivedAt: receivedAt)
    }
}
