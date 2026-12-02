import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

/// Shared infrastructure for every integration suite:
/// - one HTTP-mock-backed `Id5FetchEmulator`
/// - one IAB-keys `CMPEmulator` writing to `UserDefaults.standard` (matching the SDK's real
///   read path, and matching Android's approach of clearing the default preferences domain)
/// - a `reInit*` family that resets shared state, sets consent, wires a listener and awaits
///   the first event.
public final class IntegrationTestFixture: @unchecked Sendable {

    public static let partnerId = 173
    public static let appId = "io.id5.sdk.test"

    /// Serializes every fixture instance across the entire test module. `@Suite(.serialized)`
    /// only serializes inside one suite — across suites, Swift Testing parallelizes by
    /// default and our shared `UserDefaults.standard` + `ID5IdProviders.shared` can't survive
    /// that. Acquired in `init`, released in `deinit`. We use a semaphore (not NSLock /
    /// NSRecursiveLock) because Swift Concurrency hops the test task between threads across
    /// `await`s, and thread-owned locks crash when released from a different thread.
    private static let globalLock = DispatchSemaphore(value: 1)

    public let fetch = Id5FetchEmulator()
    public let cmp = CMPEmulator()
    public let userDefaults: UserDefaults = .standard

    public init() {
        Self.globalLock.wait()
        try? fetch.start()
        cmp.reset()
        clearCache()
        ID5IdProviders.resetShared()
    }

    deinit {
        try? fetch.stop()
        cmp.reset()
        clearCache()
        ID5IdProviders.resetShared()
        Self.globalLock.signal()
    }

    public func clearCache() {
        for key in userDefaults.dictionaryRepresentation().keys
            where key.hasPrefix("response_json_")
            || key.hasPrefix("cache_timestamp_")
            || key.hasPrefix("consent_hash_")
            || key.hasPrefix("provisioned_count_")
            || key.hasPrefix("no_id_reason_") {
            userDefaults.removeObject(forKey: key)
        }
    }

    public func defaultPartner() -> PartnerConfig {
        return PartnerConfig(partnerId: Self.partnerId, applicationId: Self.appId)
    }

    public func configFor(
        _ partner: PartnerConfig,
        refreshStrategy: RefreshStrategy = .onStartOnly,
        consentTimeoutMs: Int = 0,
        provisioningTimeoutMs: Int = 0
    ) -> ProviderConfig {
        return ProviderConfig(
            partner: partner,
            refreshStrategy: refreshStrategy,
            consentTimeoutMs: consentTimeoutMs,
            provisioningTimeoutMs: max(provisioningTimeoutMs, consentTimeoutMs),
            attTimeoutMs: 1, // ATT is non-final on macOS/Linux; short fuse keeps tests fast
            attStatusProvider: ATTStatusProviders.constant(.authorized),
            fetchEndpoint: fetch.fetchURL
        )
    }

    public func defaultConfig() -> ProviderConfig {
        return configFor(defaultPartner())
    }

    @discardableResult
    public func reInitAndAwaitId(_ config: ProviderConfig, consent: ConsentData) async throws -> ID5Id {
        let (_, listener) = reInitWithListener(config, consent: consent)
        return try await listener.awaitId()
    }

    @discardableResult
    public func reInitAndCollectIds(
        _ config: ProviderConfig,
        consent: ConsentData,
        count: Int
    ) async throws -> [ID5Id] {
        let (_, listener) = reInitWithListener(config, consent: consent)
        return try await listener.awaitIds(count)
    }

    @discardableResult
    public func reInitAndAwaitNoId(_ config: ProviderConfig, consent: ConsentData) async throws -> NoIdReason {
        let (_, listener) = reInitWithListener(config, consent: consent)
        return try await listener.awaitNoId()
    }

    @discardableResult
    public func reInitAndAwaitError(_ config: ProviderConfig, consent: ConsentData) async throws -> Error {
        let (_, listener) = reInitWithListener(config, consent: consent)
        return try await listener.awaitError()
    }

    /// Reset shared state, set consent, init the provider and attach a listener. Used by tests
    /// that need to interact with the provider after the first callback (`refreshNow`, etc.).
    @discardableResult
    public func reInitWithListener(
        _ config: ProviderConfig,
        consent: ConsentData
    ) -> (any ID5IdProvider, CapturingListener) {
        ID5IdProviders.resetShared()
        cmp.setConsent(consent)
        let listener = CapturingListener()
        let provider = ID5IdProviders.initializeShared(config)
        provider.addListener(listener)
        return (provider, listener)
    }

    /// Seed the cache with a pre-existing response as if a previous SDK session had written it.
    public func populateCache(
        partnerId: Int,
        response: FetchResponseBody,
        timestamp: TimeInterval,
        consent: ConsentData
    ) {
        cmp.setConsent(consent)
        guard let resolvedConsent = ConsentProviders.cmp().getConsent() else {
            fatalError("populateCache: consent provider returned nil for given ConsentData")
        }
        let consentHash = resolvedConsent.digest()
        userDefaults.set(response.toJSON().data(using: .utf8), forKey: "response_json_\(partnerId)")
        userDefaults.set(timestamp, forKey: "cache_timestamp_\(partnerId)")
        userDefaults.set(consentHash, forKey: "consent_hash_\(partnerId)")
        userDefaults.set(0, forKey: "provisioned_count_\(partnerId)")
    }

    public func id5FetchResponseWithEids() -> FetchResponseBody {
        var body = FetchResponseBody()
        body.universalUid = "test-uid-123"
        body.ids = [
            "id5id": [
                "source": "id5-sync.com",
                "uids": [[
                    "id": "ID5*1Ls3HtzGAldqduMJjmL2CcyuGOw9JArVgXc_LS34MC7__",
                    "atype": 1,
                    "ext": [
                        "linkType": 2,
                        "pba": "Fhqkw5e7uf4ei8WEIXviXDGQnqqkVeEgVWijP20OAngDPxw=="
                    ]
                ]]
            ],
            "euid": [
                "source": "euid.eu",
                "uids": [[
                    "id": "E4AAAAezwMkyH6T4wJwiMRLR7C7I77M2VyI8q_pQSzPLdIsfffl86arrL3FKC4T",
                    "atype": 3,
                    "ext": ["provider": "id5-sync.com"]
                ]]
            ],
            "id5-ttd": [
                "source": "adserver.org",
                "inserter": "publisher-domain.com",
                "matcher": "id5-sync.com",
                "mm": 2,
                "uids": [[
                    "id": "09d89c84-2e59-4c80-9c80-09db5f901234",
                    "atype": 1,
                    "ext": ["provider": "id5-sync.com", "rtipartner": "TDID"]
                ]]
            ]
        ]
        return body
    }
}

extension ConsentData {
    public static let testGdprConsentGranted = ConsentData.gdprConsentGranted("CPxw...")
    public static let testGppConsent = ConsentData.withGpp("DBACNYA~CPXxRfAPX", "2")
}
