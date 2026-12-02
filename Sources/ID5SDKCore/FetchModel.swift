import Foundation

internal enum NoIdError: Error {
    case restricted
    case noConsent
    case attBlocked
    case unknown

    var asReason: NoIdReason {
        switch self {
        case .restricted: return .restricted
        case .noConsent: return .noConsent
        case .attBlocked: return .attBlocked
        case .unknown: return .unknown
        }
    }
}

internal struct HttpError: Error {
    let status: Int
    let body: Data?
}

internal struct CacheControl: Decodable, Sendable {
    let maxAgeSec: Int

    enum CodingKeys: String, CodingKey {
        case maxAgeSec = "max_age_sec"
    }
}

internal struct FetchRequest: Sendable {
    let partner: Int
    let origin: String
    let originVersion: String
    let appid: String?
    let appVersion: String?
    let ua: String?
    let acceptLanguage: String?
    let signature: String?
    let gdpr: Int?
    let gdprConsent: String?
    let allowedVendors: [String]?
    let usPrivacy: String?
    let gppSid: String?
    let gppString: String?
    let maid: String?
    let maidType: String?
    let idfv: String?
    let att: Int?
    let hem: String?
    let phone: String?
    let puid: String?
    let nb: Int
    let trace: Bool

    init(
        partner: Int,
        appid: String? = nil,
        appVersion: String? = nil,
        ua: String? = nil,
        acceptLanguage: String? = nil,
        signature: String? = nil,
        gdprApplies: Bool? = nil,
        gdprConsent: String? = nil,
        allowedVendors: [String]? = nil,
        usPrivacy: String? = nil,
        gppSid: String? = nil,
        gppString: String? = nil,
        maid: String? = nil,
        maidType: String? = nil,
        idfv: String? = nil,
        att: Int? = nil,
        hem: String? = nil,
        phone: String? = nil,
        puid: String? = nil,
        nb: Int = 0,
        trace: Bool = false
    ) {
        self.partner = partner
        self.origin = "ios-sdk"
        self.originVersion = ID5SDK.version
        self.appid = appid
        self.appVersion = appVersion
        self.ua = ua
        self.acceptLanguage = acceptLanguage
        self.signature = signature
        self.gdpr = gdprApplies.map { $0 ? 1 : 0 }
        self.gdprConsent = gdprConsent
        self.allowedVendors = allowedVendors
        self.usPrivacy = usPrivacy
        self.gppSid = gppSid
        self.gppString = gppString
        self.maid = maid
        self.maidType = maidType
        self.idfv = idfv
        self.att = att
        self.hem = hem
        self.phone = phone
        self.puid = puid
        self.nb = nb
        self.trace = trace
    }

    func toJSON() throws -> Data {
        var dict: [String: Any] = [
            "partner": partner,
            "origin": origin,
            "originVersion": originVersion,
            "nb": nb
        ]
        dict["appid"] = appid
        dict["appVersion"] = appVersion
        dict["ver"] = appVersion
        dict["ua"] = ua
        dict["accept_language"] = acceptLanguage
        dict["signature"] = signature
        dict["gdpr"] = gdpr
        dict["gdpr_consent"] = gdprConsent
        dict["allowed_vendors"] = allowedVendors
        dict["us_privacy"] = usPrivacy
        dict["gpp_sid"] = gppSid
        dict["gpp_string"] = gppString
        dict["maid"] = maid
        dict["maid_type"] = maidType
        dict["idfv"] = idfv
        dict["att"] = att
        dict["hem"] = hem
        dict["phone"] = phone
        dict["puid"] = puid
        if trace { dict["_trace"] = true }
        return try JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
    }
}

internal struct FetchResponse: Sendable {

    static let defaultMaxAge: TimeInterval = 2 * 60 * 60

    let universalUid: String
    let signature: String
    let cacheControl: CacheControl?
    let eids: [String: Data]
    let createdAt: Date
    let jurisdiction: String?
    let id5Consent: Bool
    let rawData: Data
    let receivedAt: Date

    var isValid: Bool {
        return !universalUid.isEmpty && !signature.isEmpty
    }

    /// Whether the server returned a real ID5 user id (as opposed to a sentinel
    /// value such as `"0"`/empty/missing). Used together with `id5Consent` to
    /// decide if the response carries an actionable identity.
    var isId5Id: Bool {
        return universalUid.hasPrefix("ID5")
    }

    var expiresAt: Date {
        let serverMaxAge = cacheControl?.maxAgeSec ?? 0
        let maxAgeSec = serverMaxAge > 0
            ? TimeInterval(serverMaxAge)
            : Self.defaultMaxAge
        return receivedAt.addingTimeInterval(maxAgeSec)
    }

    static func parse(_ rawData: Data, receivedAt: Date) throws -> FetchResponse {
        let decoder = JSONDecoder()
        let json = try decoder.decode(JSON.self, from: rawData)

        var eids: [String: Data] = [:]
        if let root = try JSONSerialization.jsonObject(with: rawData) as? [String: Any],
           let ids = root["ids"] as? [String: Any] {
            for (key, value) in ids {
                eids[key] = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            }
        }

        return FetchResponse(
            universalUid: json.universalUid ?? "",
            signature: json.signature ?? "",
            cacheControl: json.cacheControl,
            eids: eids,
            createdAt: json.createdAt.flatMap(parseISO8601) ?? Date(timeIntervalSince1970: 0),
            jurisdiction: json.privacy?.jurisdiction,
            id5Consent: json.privacy?.id5Consent ?? false,
            rawData: rawData,
            receivedAt: receivedAt
        )
    }

    private struct JSON: Decodable {
        let universalUid: String?
        let signature: String?
        let cacheControl: CacheControl?
        let createdAt: String?
        let privacy: Privacy?

        // swiftlint:disable:next nesting
        enum CodingKeys: String, CodingKey {
            case universalUid = "universal_uid"
            case signature
            case cacheControl = "cache_control"
            case createdAt = "created_at"
            case privacy
        }
    }

    private struct Privacy: Decodable {
        let jurisdiction: String?
        let id5Consent: Bool?

        // swiftlint:disable:next nesting
        enum CodingKeys: String, CodingKey {
            case jurisdiction
            case id5Consent = "id5_consent"
        }
    }
}

private func parseISO8601(_ raw: String) -> Date? {
    var trimmed = raw
    if let dot = raw.firstIndex(of: "."),
       raw.distance(from: raw.startIndex, to: dot) >= 19 {
        trimmed = String(raw[..<dot]) + "Z"
    }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: trimmed)
}

extension ID5Id {
    init(from response: FetchResponse, isFromCache: Bool) {
        self.init(
            userId: response.universalUid,
            signature: response.signature,
            isFromCache: isFromCache,
            createdAt: response.createdAt,
            fetchedAt: response.receivedAt,
            expiresAt: response.expiresAt,
            eids: response.eids
        )
    }
}
