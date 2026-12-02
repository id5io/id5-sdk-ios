import Foundation

internal protocol Clock: Sendable {
    func now() -> Date
}

internal struct SystemClock: Clock {
    func now() -> Date { Date() }
}

internal enum CacheEntry {
    case empty
    /// `stale` (>14d) suppresses cache-serve; `expired` (past `response.expiresAt`,
    /// typically `cache_control.max_age_sec`) only triggers a refresh but the entry
    /// is still served.
    case withId(id: ID5Id, consentHash: String, stale: Bool, expired: Bool)
    /// For noId there is no soft-vs-hard distinction: `expired` (>2h since saveNoId)
    /// both triggers refresh AND suppresses cache-serve.
    case withoutId(reason: NoIdReason, consentHash: String, expired: Bool)

    func requiresRefresh(consent: Consent) -> Bool {
        switch self {
        case .empty:
            return true
        case .withId(_, let consentHash, let stale, let expired):
            return stale || expired || consentHash != consent.digest()
        case .withoutId(_, let consentHash, let expired):
            return expired || consentHash != consent.digest()
        }
    }

    /// Whether this entry can be served to a listener as-is, without waiting for a refresh.
    /// - `.empty` → never.
    /// - `.withId` → unless stale (>14d). An expired (past `response.expiresAt`) but
    ///   not-stale id is still deliverable — its signature is the best info on device.
    ///   A consent change does not suppress serving either; the server's next response
    ///   is the authority on whether that id remains valid.
    /// - `.withoutId` → only when fully fresh (`!expired && consentMatches`). A noId
    ///   reason is consent-derived and 2h-bounded; a stale or mismatched cached reason
    ///   may not apply anymore.
    func isDeliverable(consent: Consent) -> Bool {
        switch self {
        case .empty:
            return false
        case .withId(_, _, let stale, _):
            return !stale
        case .withoutId(_, let consentHash, let expired):
            return !expired && consentHash == consent.digest()
        }
    }
}

internal protocol ID5IdCache: Sendable {
    func getEntry(consent: Consent) -> CacheEntry
    func saveId(consent: Consent, response: FetchResponse)
    func saveNoId(consent: Consent, reason: NoIdReason)
    func clear()
    func getProvisionedCount(consent: Consent) -> Int
    func markIdProvisioned(consent: Consent)
}

internal final class UserDefaultsID5IdCache: ID5IdCache, @unchecked Sendable {

    private static let logger = LoggerFactory.getLogger(category: "UserDefaultsID5IdCache")
    static let expiryDuration: TimeInterval = 90 * 24 * 60 * 60
    static let staleThreshold: TimeInterval = 14 * 24 * 60 * 60
    static let noIdDuration: TimeInterval = 2 * 60 * 60

    private let userDefaults: UserDefaults
    private let clock: Clock
    private let responseKey: String
    private let timestampKey: String
    private let consentKey: String
    private let provisionedCountKey: String
    private let noIdReasonKey: String

    init(userDefaults: UserDefaults, partner: PartnerConfig, clock: Clock = SystemClock()) {
        self.userDefaults = userDefaults
        self.clock = clock
        let partnerId = partner.partnerId
        self.responseKey = "response_json_\(partnerId)"
        self.timestampKey = "cache_timestamp_\(partnerId)"
        self.consentKey = "consent_hash_\(partnerId)"
        self.provisionedCountKey = "provisioned_count_\(partnerId)"
        self.noIdReasonKey = "no_id_reason_\(partnerId)"
    }

    func getEntry(consent: Consent) -> CacheEntry {
        if !accessAllowed(consent) {
            Self.logger.debug("Access not allowed. Clearing and returning empty")
            clear()
            return .empty
        }

        let responseData = userDefaults.data(forKey: responseKey)
        let noIdReasonData = userDefaults.string(forKey: noIdReasonKey)

        if responseData == nil && noIdReasonData == nil {
            Self.logger.debug("No cached response found. Returning empty")
            return .empty
        }

        guard let consentData = userDefaults.string(forKey: consentKey) else {
            Self.logger.debug("Counldn't find saved consent data. Clearing and returning empty")
            clear() // response has been successfuly read but w/o consent data, means invalid
            return .empty
        }
        let timestamp = userDefaults.double(forKey: timestampKey)

        if clock.now().timeIntervalSince1970 - timestamp > Self.expiryDuration {
            Self .logger.debug("Cache expired. Clearing and returning empty")
            clear()
            return .empty
        }

        if let responseData {
            return idEntry(responseData, timestamp, consentData)
        }
        if let noIdReasonData {
            return noIdEntry(noIdReasonData, timestamp, consentData)
        }

        return .empty
    }

    func saveId(consent: Consent, response: FetchResponse) {
        if !accessAllowed(consent) {
            Self.logger.debug("Access not allowed. Nothing written, clearing old entries if any")
            clear()
            return
        }
        userDefaults.set(response.rawData, forKey: responseKey)
        userDefaults.set(consent.digest(), forKey: consentKey)
        userDefaults.set(response.receivedAt.timeIntervalSince1970, forKey: timestampKey)
        userDefaults.set(0, forKey: provisionedCountKey)
        userDefaults.removeObject(forKey: noIdReasonKey)
    }

    func saveNoId(consent: Consent, reason: NoIdReason) {
        if !accessAllowed(consent) {
            Self.logger.debug("Access not allowed. Nothing written, cleaning old entries if any")
            clear()
            return
        }

        userDefaults.set(reason.rawValue, forKey: noIdReasonKey)
        userDefaults.set(consent.digest(), forKey: consentKey)
        userDefaults.set(clock.now().timeIntervalSince1970, forKey: timestampKey)
        userDefaults.set(0, forKey: provisionedCountKey)
        userDefaults.removeObject(forKey: responseKey)
    }

    func clear() {
        userDefaults.removeObject(forKey: responseKey)
        userDefaults.removeObject(forKey: timestampKey)
        userDefaults.removeObject(forKey: consentKey)
        userDefaults.removeObject(forKey: provisionedCountKey)
        userDefaults.removeObject(forKey: noIdReasonKey)
    }

    func getProvisionedCount(consent: Consent) -> Int {
        if !accessAllowed(consent) {
            return 0
        }
        return userDefaults.integer(forKey: provisionedCountKey)
    }

    func markIdProvisioned(consent: Consent) {
        if !accessAllowed(consent) {
            return
        }
        let currentValue = userDefaults.integer(forKey: provisionedCountKey)
        userDefaults.set(currentValue + 1, forKey: provisionedCountKey)
    }

    private func accessAllowed(_ consent: Consent) -> Bool {
        return consent.canAccessDevice()
    }

    private func noIdEntry(_ noIdReason: String, _ timestamp: Double, _ consentData: String) -> CacheEntry {
        let expired = clock.now().timeIntervalSince1970 - timestamp > Self.noIdDuration
        guard let reason = NoIdReason(rawValue: noIdReason) else {
            Self.logger.warn("Failed to parse NoIdReason from cache: \(noIdReason)")
            return .withoutId(reason: NoIdReason.unknown, consentHash: consentData, expired: expired)
        }
        return .withoutId(reason: reason, consentHash: consentData, expired: expired)
    }

    private func idEntry(_ responseData: Data, _ timestamp: Double, _ consentData: String) -> CacheEntry {
        do {
            let receivedAt = Date(timeIntervalSince1970: timestamp)
            let fetchResponse = try FetchResponse.parse(responseData, receivedAt: receivedAt)
            let id5Id = ID5Id(from: fetchResponse, isFromCache: true)
            let now = clock.now()
            let stale = now.timeIntervalSince1970 - timestamp > Self.staleThreshold
            let expired = now > fetchResponse.expiresAt
            return .withId(id: id5Id, consentHash: consentData, stale: stale, expired: expired)
        } catch {
            Self.logger.warn("Failed to parse ID5 ID from cache: \(error)")
            clear()
            return .empty
        }
    }

}
