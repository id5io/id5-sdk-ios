import Foundation
import Testing
@testable import ID5SDKCore

@Suite("FetchRequestTests")
struct FetchRequestTests {

    @Test("required-only request emits only required keys")
    func requiredOnly() throws {
        let req = FetchRequest(partner: 173)
        let json = try parse(try req.toJSON())

        #expect(json["partner"] as? Int == 173)
        #expect(json["origin"] as? String == "ios-sdk")
        #expect(json["originVersion"] as? String == ID5SDK.version)
        #expect(json["nb"] as? Int == 0)

        let optionalKeys = [
            "appid", "appVersion", "ver", "ua", "accept_language",
            "signature", "gdpr", "gdpr_consent", "allowed_vendors",
            "us_privacy", "gpp_sid", "gpp_string",
            "maid", "maid_type", "hem", "phone", "puid", "_trace"
        ]
        for key in optionalKeys {
            #expect(json[key] == nil, "expected key '\(key)' to be absent")
        }
    }

    @Test("all fields populated emits all keys")
    func fullyPopulated() throws {
        let req = FetchRequest(
            partner: 173,
            appid: "io.id5.sample",
            appVersion: "1.2.3",
            ua: "Mozilla/5.0 (iPhone)",
            acceptLanguage: "en-US",
            signature: "sig",
            gdprApplies: true,
            gdprConsent: "CONSENT",
            allowedVendors: ["131", "32"],
            usPrivacy: "1YYY",
            gppSid: "5",
            gppString: "GPP",
            maid: "idfa-uuid",
            maidType: "IDFA",
            hem: "hem-hash",
            phone: "phone-hash",
            puid: "puid-1",
            nb: 7,
            trace: true
        )
        let json = try parse(try req.toJSON())

        #expect(json["partner"] as? Int == 173)
        #expect(json["appid"] as? String == "io.id5.sample")
        #expect(json["appVersion"] as? String == "1.2.3")
        #expect(json["ver"] as? String == "1.2.3")
        #expect(json["ua"] as? String == "Mozilla/5.0 (iPhone)")
        #expect(json["accept_language"] as? String == "en-US")
        #expect(json["signature"] as? String == "sig")
        #expect(json["gdpr"] as? Int == 1)
        #expect(json["gdpr_consent"] as? String == "CONSENT")
        #expect(json["allowed_vendors"] as? [String] == ["131", "32"])
        #expect(json["us_privacy"] as? String == "1YYY")
        #expect(json["gpp_sid"] as? String == "5")
        #expect(json["gpp_string"] as? String == "GPP")
        #expect(json["maid"] as? String == "idfa-uuid")
        #expect(json["maid_type"] as? String == "IDFA")
        #expect(json["hem"] as? String == "hem-hash")
        #expect(json["phone"] as? String == "phone-hash")
        #expect(json["puid"] as? String == "puid-1")
        #expect(json["nb"] as? Int == 7)
        #expect(json["_trace"] as? Bool == true)
    }

    @Test("appVersion is emitted under both 'appVersion' and 'ver'")
    func appVersionAlias() throws {
        let req = FetchRequest(partner: 1, appVersion: "9.9")
        let json = try parse(try req.toJSON())

        #expect(json["appVersion"] as? String == "9.9")
        #expect(json["ver"] as? String == "9.9")
    }

    @Test("appVersion nil omits both 'appVersion' and 'ver'")
    func appVersionAbsent() throws {
        let req = FetchRequest(partner: 1)
        let json = try parse(try req.toJSON())

        #expect(json["appVersion"] == nil)
        #expect(json["ver"] == nil)
    }

    @Test("gdprApplies maps to int 0/1, nil drops the key",
          arguments: [
            (true as Bool?, 1 as Int?, true),
            (false as Bool?, 0 as Int?, true),
            (nil as Bool?, nil as Int?, false)
          ])
    func gdprMapping(input: Bool?, expected: Int?, keyPresent: Bool) throws {
        let req = FetchRequest(partner: 1, gdprApplies: input)
        let json = try parse(try req.toJSON())

        if keyPresent {
            #expect(json["gdpr"] as? Int == expected)
        } else {
            #expect(json["gdpr"] == nil)
        }
    }

    @Test("trace=false omits '_trace' key")
    func traceFalseAbsent() throws {
        let req = FetchRequest(partner: 1, trace: false)
        let json = try parse(try req.toJSON())
        #expect(json["_trace"] == nil)
    }

    @Test("trace=true emits '_trace': true")
    func traceTruePresent() throws {
        let req = FetchRequest(partner: 1, trace: true)
        let json = try parse(try req.toJSON())
        #expect(json["_trace"] as? Bool == true)
    }

    private func parse(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
