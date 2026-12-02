import Foundation
import Testing
@testable import ID5SDKCore

@Suite("DefaultID5IdFetcherTests")
struct DefaultID5IdFetcherTests {

    private static let validResponseJson = Data("""
        {
            "universal_uid": "ID5*server-uid",
            "signature": "ID5+server-sig",
            "cache_control": { "max_age_sec": 3600 },
            "created_at": "2024-01-15T10:40:29Z",
            "privacy": { "jurisdiction": "GDPR", "id5_consent": true },
            "ids": {
                "id5id": { "source": "id5-sync.com", "uids": [{ "id": "u1" }] }
            }
        }
        """.utf8)

    @Test("valid response is returned")
    func happyPath() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Result<FetchResponse, Error>>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            captured.value = result
        }

        let response = try #require(try captured.value?.get())
        #expect(response.universalUid == "ID5*server-uid")
        #expect(response.signature == "ID5+server-sig")
        #expect(response.eids["id5id"] != nil)
        #expect(response.rawData == Self.validResponseJson)
    }

    @Test("response carries cache_control for downstream cache layer")
    func cacheControlPresent() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        let captured = Box<FetchResponse>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            captured.value = try? result.get()
        }

        let response = try #require(captured.value)
        #expect(response.cacheControl?.maxAgeSec == 3600)
    }

    @Test("request body carries partner id and nb")
    func bodyHasPartnerAndNb() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 5) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["partner"] as? Int == 173)
        #expect(body["nb"] as? Int == 5)
        #expect(body["origin"] as? String == "ios-sdk")
    }

    @Test("request body carries resolved ua and accept_language from signals")
    func bodyHasDeviceInfo() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["ua"] as? String == "test-ua")
        #expect(body["accept_language"] as? String == "en-US")
    }

    @Test("request body carries IDFA from SignalsProvider (maid + maid_type='IDFA')")
    func bodyHasIdfa() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let signals = ConstantSignalsProvider(idfa: "TEST-IDFA-1234", idfv: nil)
        let fetcher = makeFetcher(client: client, signalsProvider: signals)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["maid"] as? String == "TEST-IDFA-1234")
        #expect(body["maid_type"] as? String == "IDFA")
    }

    @Test("request body omits maid + maid_type when SignalsProvider has no IDFA")
    func bodyOmitsIdfaWhenAbsent() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let signals = ConstantSignalsProvider(idfa: nil, idfv: "TEST-IDFV")
        let fetcher = makeFetcher(client: client, signalsProvider: signals)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["maid"] == nil)
        #expect(body["maid_type"] == nil)
    }

    @Test("request body carries IDFV from SignalsProvider")
    func bodyHasIdfv() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let signals = ConstantSignalsProvider(idfa: nil, idfv: "TEST-IDFV-9999")
        let fetcher = makeFetcher(client: client, signalsProvider: signals)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["idfv"] as? String == "TEST-IDFV-9999")
    }

    @Test("request body omits idfv when SignalsProvider returns nil")
    func bodyOmitsIdfvWhenAbsent() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["idfv"] == nil)
    }

    @Test("request body carries att=1 when SignalsProvider signals ATT denied/restricted")
    func bodyHasAttOneWhenDenied() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let signals = ConstantSignalsProvider(att: 1)
        let fetcher = makeFetcher(client: client, signalsProvider: signals)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["att"] as? Int == 1)
    }

    @Test("request body carries att=0 when SignalsProvider signals ATT authorized")
    func bodyHasAttZeroWhenAuthorized() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let signals = ConstantSignalsProvider(att: 0)
        let fetcher = makeFetcher(client: client, signalsProvider: signals)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["att"] as? Int == 0)
    }

    @Test("request body omits att when SignalsProvider returns nil (notDetermined)")
    func bodyOmitsAttWhenNotDetermined() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["att"] == nil)
    }

    @Test("request body carries signals from PartnerConfig")
    func bodyHasSignalsFromConfig() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let cfg = ProviderConfig(
            partner: PartnerConfig(
                partnerId: 173,
                applicationId: "io.id5.override",
                applicationVersion: "9.9.9",
                hashedEmail: HashedSignal(hash: String(repeating: "a", count: 64)),
                hashedPhone: HashedSignal(hash: String(repeating: "b", count: 64)),
                partnerUserId: "puid-1",
                allowedVendors: ["131", "32"]
            )
        )
        let fetcher = makeFetcher(client: client, config: cfg)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["appid"] as? String == "io.id5.override")
        #expect(body["appVersion"] as? String == "9.9.9")
        #expect(body["hem"] as? String == String(repeating: "a", count: 64))
        #expect(body["phone"] as? String == String(repeating: "b", count: 64))
        #expect(body["puid"] as? String == "puid-1")
        #expect(body["allowed_vendors"] as? [String] == ["131", "32"])
    }

    @Test("request body carries consent fields")
    func bodyHasConsent() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        let consent = Consent.ofRaw(
            gdprApplies: true,
            tcfConsentString: "CO-consent",
            usPrivacyString: "1YYY",
            gppString: "GPP",
            gppSid: "5"
        )
        fetcher.fetch(consent: consent, cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["gdpr"] as? Int == 1)
        #expect(body["gdpr_consent"] as? String == "CO-consent")
        #expect(body["us_privacy"] as? String == "1YYY")
        #expect(body["gpp_string"] as? String == "GPP")
        #expect(body["gpp_sid"] as? String == "5")
    }

    @Test("cachedId.signature is forwarded as 'signature' in body")
    func bodyHasCachedSignature() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        let cached = ID5Id(
            userId: "old",
            signature: "PREV-SIG",
            isFromCache: true,
            createdAt: .now,
            fetchedAt: .now,
            expiresAt: .now
        )
        fetcher.fetch(consent: Consent(), cachedId: cached, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["signature"] as? String == "PREV-SIG")
    }

    @Test("no cachedId means no 'signature' key in body")
    func bodyOmitsSignatureWithoutCache() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Self.validResponseJson))
        let fetcher = makeFetcher(client: client)

        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { _ in }

        let body = try bodyAsDict(try #require(client.capturedBody))
        #expect(body["signature"] == nil)
    }

}

@Suite("DefaultID5IdFetcher — error mapping")
struct DefaultID5IdFetcherErrorMappingTests {

    @Test("sentinel uid + id5_consent=false → NoIdError.noConsent",
          arguments: [
            (#"{"universal_uid":"0","signature":"sig","privacy":{"id5_consent":false}}"#, "explicit false"),
            (#"{"universal_uid":"0","signature":"sig","privacy":{}}"#, "missing id5_consent"),
            (#"{"universal_uid":"0","signature":"sig"}"#, "missing privacy"),
            (#"{"universal_uid":"","signature":"sig","privacy":{"id5_consent":false}}"#, "empty uid")
          ])
    func noConsentGateFires(json: String, name: String) throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Data(json.utf8)))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Error>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .failure(let err) = result { captured.value = err }
        }

        let err = try #require(captured.value as? NoIdError, "scenario: \(name)")
        #expect(err == .noConsent, "scenario: \(name)")
    }

    @Test("real ID5 uid wins regardless of id5_consent",
          arguments: [
            (#"{"universal_uid":"ID5*real","signature":"sig","privacy":{"id5_consent":false}}"#, "consent=false"),
            (#"{"universal_uid":"ID5*real","signature":"sig","privacy":{}}"#, "consent missing"),
            (#"{"universal_uid":"ID5*real","signature":"sig"}"#, "privacy missing")
          ])
    func realUidWins(json: String, name: String) throws {
        let client = FakeHttpClient()
        client.scriptResponse(.success(Data(json.utf8)))
        let fetcher = makeFetcher(client: client)

        let captured = Box<FetchResponse>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .success(let response) = result { captured.value = response }
        }

        let response = try #require(captured.value, "scenario: \(name)")
        #expect(response.universalUid == "ID5*real", "scenario: \(name)")
    }

    @Test("sentinel uid + explicit id5_consent=true → success (server affirmed)")
    func sentinelWithExplicitConsent() throws {
        let json = #"{"universal_uid":"0","signature":"sig","privacy":{"id5_consent":true}}"#
        let client = FakeHttpClient()
        client.scriptResponse(.success(Data(json.utf8)))
        let fetcher = makeFetcher(client: client)

        let captured = Box<FetchResponse>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .success(let response) = result { captured.value = response }
        }

        let response = try #require(captured.value)
        #expect(response.universalUid == "0")
        #expect(response.id5Consent == true)
    }

    @Test("HTTP error from client is forwarded unchanged")
    func httpErrorForwarded() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.failure(HttpError(status: 500, body: nil)))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Error>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .failure(let err) = result { captured.value = err }
        }

        let err = try #require(captured.value as? HttpError)
        #expect(err.status == 500)
    }

    @Test("URLSession error with _NSURLErrorBlockedTrackerFailureKey at top level → NoIdError.attBlocked")
    func attBlockedAtTopLevel() throws {
        let client = FakeHttpClient()
        let error = NSError(
            domain: NSURLErrorDomain,
            code: -1009,
            userInfo: ["_NSURLErrorBlockedTrackerFailureKey": true]
        )
        client.scriptResponse(.failure(error))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Error>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .failure(let err) = result { captured.value = err }
        }

        let err = try #require(captured.value as? NoIdError)
        #expect(err == .attBlocked)
    }

    @Test("URLSession error with _NSURLErrorBlockedTrackerFailureKey in NSUnderlyingError → NoIdError.attBlocked")
    func attBlockedInUnderlying() throws {
        let client = FakeHttpClient()
        let underlying = NSError(
            domain: "kCFErrorDomainCFNetwork",
            code: -1009,
            userInfo: ["_NSURLErrorBlockedTrackerFailureKey": true]
        )
        let error = NSError(
            domain: NSURLErrorDomain,
            code: -1009,
            userInfo: [NSUnderlyingErrorKey: underlying]
        )
        client.scriptResponse(.failure(error))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Error>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .failure(let err) = result { captured.value = err }
        }

        let err = try #require(captured.value as? NoIdError)
        #expect(err == .attBlocked)
    }

    @Test("plain URLSession error without tracker marker is forwarded unchanged")
    func plainUrlErrorForwarded() throws {
        let client = FakeHttpClient()
        let error = NSError(domain: NSURLErrorDomain, code: -1009, userInfo: [:])
        client.scriptResponse(.failure(error))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Error>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .failure(let err) = result { captured.value = err }
        }

        let err = try #require(captured.value as? NSError)
        #expect(err.domain == NSURLErrorDomain)
        #expect(err.code == -1009)
    }

    @Test("NoIdError.restricted from client (HTTP 204) is forwarded unchanged")
    func restrictedForwarded() throws {
        let client = FakeHttpClient()
        client.scriptResponse(.failure(NoIdError.restricted))
        let fetcher = makeFetcher(client: client)

        let captured = Box<Error>()
        fetcher.fetch(consent: Consent(), cachedId: nil, nb: 0) { result in
            if case .failure(let err) = result { captured.value = err }
        }

        let err = try #require(captured.value as? NoIdError)
        #expect(err == .restricted)
    }
}

private func makeFetcher(
    client: FakeHttpClient,
    config: ProviderConfig? = nil,
    signalsProvider: any SignalsProvider = ConstantSignalsProvider(
        acceptLanguage: "en-US",
        resolvedUA: "test-ua"
    )
) -> DefaultID5IdFetcher {
    let cfg = config ?? ProviderConfig(
        partner: PartnerConfig(partnerId: 173)
    )
    return DefaultID5IdFetcher(
        httpClient: client,
        config: cfg,
        signalsProvider: signalsProvider
    )
}

private func bodyAsDict(_ data: Data) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

/// Sendable mutable cell for capturing values from @Sendable test closures.
private final class Box<T>: @unchecked Sendable {
    var value: T?
}

private final class FakeHttpClient: HttpFetchClient, @unchecked Sendable {

    private let lock = NSLock()
    private var scripted: Result<Data, Error> = .success(Data())
    private var _capturedBody: Data?

    func scriptResponse(_ result: Result<Data, Error>) {
        lock.lock(); defer { lock.unlock() }
        scripted = result
    }

    var capturedBody: Data? {
        lock.lock(); defer { lock.unlock() }
        return _capturedBody
    }

    func fetch(
        body: Data,
        completion: @escaping @Sendable (Result<Data, Error>) -> Void
    ) {
        lock.lock()
        _capturedBody = body
        let result = scripted
        lock.unlock()
        completion(result)
    }
}
