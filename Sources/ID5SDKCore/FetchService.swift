import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

internal protocol ID5IdFetcher: Sendable {
    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    )
}

internal protocol HttpFetchClient: Sendable {
    func fetch(
        body: Data,
        completion: @escaping @Sendable (Result<Data, Error>) -> Void
    )
}

internal final class DefaultHttpFetchClient: HttpFetchClient {

    private static let logger = LoggerFactory.getLogger(category: "DefaultHttpFetchClient")
    private static let timeoutSeconds: TimeInterval = 10

    private let endpoint: URL
    private let session: URLSession

    init(endpoint: URL, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    func fetch(
        body: Data,
        completion: @escaping @Sendable (Result<Data, Error>) -> Void
    ) {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = DefaultHttpFetchClient.timeoutSeconds

        Self.logger.debug("POST \(endpoint.absoluteString) body=\(String(data: body, encoding: .utf8) ?? "<non-utf8>")")

        let task = session.dataTask(with: request) { data, response, error in
            if let error = error {
                Self.logger.error("network error \(String(describing: error))")
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(HttpError(status: -1, body: data)))
                return
            }
            Self.logger.debug("response \(http.statusCode) body=\(data?.count ?? 0)B")
            let bodyText = data.flatMap { String(data: $0, encoding: .utf8) } ?? "<empty>"
            switch http.statusCode {
            case 200:
                Self.logger.debug("response 200 body=\(bodyText)")
                completion(.success(data ?? Data()))
            case 204:
                completion(.failure(NoIdError.restricted))
            default:
                Self.logger.error("unexpected response code: \(http.statusCode) body=\(bodyText)")
                completion(.failure(HttpError(status: http.statusCode, body: data)))
            }
        }
        task.resume()
    }
}

internal final class DefaultID5IdFetcher: ID5IdFetcher {

    private static let logger = LoggerFactory.getLogger(category: "DefaultID5IdFetcher")
    private static let blockedTrackerKey = "_NSURLErrorBlockedTrackerFailureKey"

    private let config: ProviderConfig
    private let httpClient: any HttpFetchClient
    private let signalsProvider: any SignalsProvider

    init(
        httpClient: any HttpFetchClient,
        config: ProviderConfig,
        signalsProvider: any SignalsProvider
    ) {
        self.httpClient = httpClient
        self.config = config
        self.signalsProvider = signalsProvider
    }

    func fetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        signalsProvider.resolveUA(timeoutMs: config.uaTimeoutMs) { ua in
            self.performFetch(consent: consent, cachedId: cachedId, nb: nb, ua: ua, completion: completion)
        }
    }

    private func performFetch(
        consent: Consent,
        cachedId: ID5Id?,
        nb: Int,
        ua: String,
        completion: @escaping @Sendable (Result<FetchResponse, Error>) -> Void
    ) {
        let body: Data
        do {
            body = try buildRequestBody(consent: consent, cachedId: cachedId, nb: nb, ua: ua)
        } catch {
            Self.logger.error("Failed to create request: \(error)")
            completion(.failure(error))
            return
        }

        httpClient.fetch(body: body) { result in
            switch result {
            case .success(let responseJson):
                do {
                    let response = try FetchResponse.parse(responseJson, receivedAt: Date.now)
                    // Real ID5 uid wins (server issued it, treat as authoritative). Sentinel
                    // uid is only acceptable when the server explicitly affirms id5_consent.
                    guard response.isId5Id || response.id5Consent else {
                        Self.logger.error("No consent")
                        completion(.failure(NoIdError.noConsent))
                        return
                    }
                    completion(.success(response))
                } catch {
                    Self.logger.error("Failed to parse response: \(error)")
                    completion(.failure(error))
                }
            case .failure(let error):
                Self.logger.error("Failed to fetch: \(error)")
                if Self.isATTBlocked(error) {
                    completion(.failure(NoIdError.attBlocked))
                } else {
                    completion(.failure(error))
                }
            }
        }
    }

    private func buildRequestBody(consent: Consent, cachedId: ID5Id?, nb: Int, ua: String) throws -> Data {
        let partner = self.config.partner
        let idfa = signalsProvider.currentIDFA(consent)
        let fetchRequest = FetchRequest(
            partner: partner.partnerId,
            appid: partner.applicationId,
            appVersion: partner.applicationVersion,
            ua: ua,
            acceptLanguage: signalsProvider.currentAcceptLanguage(),
            signature: cachedId?.signature,
            gdprApplies: consent.gdprApplies,
            gdprConsent: consent.tcfConsentString.raw,
            allowedVendors: partner.allowedVendors,
            usPrivacy: consent.usPrivacyString.raw,
            gppSid: consent.gppSid.raw,
            gppString: consent.gppString.raw,
            maid: idfa,
            maidType: idfa != nil ? "IDFA" : nil,
            idfv: signalsProvider.currentIDFV(consent),
            att: signalsProvider.attSignal(consent),
            hem: partner.hashedEmail?.value,
            phone: partner.hashedPhone?.value,
            puid: partner.partnerUserId,
            nb: nb,
            trace: ID5SDK.traceEnabled
        )
        return try fetchRequest.toJSON()
    }

    private static func isATTBlocked(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.userInfo[blockedTrackerKey] as? Bool == true {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.userInfo[blockedTrackerKey] as? Bool == true {
            return true
        }
        return false
    }
}
