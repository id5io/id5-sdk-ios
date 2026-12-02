import Foundation
import Testing
@testable import ID5SDKCore

@Suite("FetchResponseTests")
struct FetchResponseTests {

    private static let fullJson = Data("""
    {
        "universal_uid": "ID5*abc123",
        "signature": "ID5+sig",
        "cache_control": { "max_age_sec": 3600 },
        "created_at": "2024-01-15T10:40:29.826680248Z",
        "privacy": { "jurisdiction": "GDPR", "id5_consent": true },
        "ids": {
            "id5id": { "source": "id5-sync.com", "uids": [{ "id": "u1", "atype": 1, "pba": "XYZ" }] },
            "trueLinkId": { "source": "true-link.com", "uids": [{ "id": "t1" }] }
        }
    }
    """.utf8)

    private static let receivedAt = Date(timeIntervalSince1970: 1_000_000)

    @Test("parses all top-level fields")
    func happyPath() throws {
        let response = try FetchResponse.parse(Self.fullJson, receivedAt: Self.receivedAt)
        #expect(response.universalUid == "ID5*abc123")
        #expect(response.signature == "ID5+sig")
        #expect(response.cacheControl?.maxAgeSec == 3600)
        #expect(response.jurisdiction == "GDPR")
        #expect(response.id5Consent == true)
        #expect(response.isValid)
    }

    @Test("created_at with nanoseconds is parsed (truncated to seconds)")
    func nanosecondTimestamp() throws {
        let response = try FetchResponse.parse(Self.fullJson, receivedAt: Self.receivedAt)
        // 2024-01-15T10:40:29Z = 1705315229
        #expect(Int(response.createdAt.timeIntervalSince1970) == 1705315229)
    }

    @Test("created_at without fractional seconds also parses")
    func wholeSecondTimestamp() throws {
        let json = Data("""
        { "universal_uid": "u", "signature": "s", "created_at": "2024-01-15T10:40:29Z" }
        """.utf8)
        let response = try FetchResponse.parse(json, receivedAt: Self.receivedAt)
        #expect(Int(response.createdAt.timeIntervalSince1970) == 1705315229)
    }

    @Test("missing optional fields decode to defaults")
    func missingOptionals() throws {
        let json = Data("""
        { "universal_uid": "u", "signature": "s" }
        """.utf8)
        let response = try FetchResponse.parse(json, receivedAt: Self.receivedAt)
        #expect(response.cacheControl == nil)
        #expect(response.jurisdiction == nil)
        #expect(response.id5Consent == false)
        #expect(response.eids.isEmpty)
    }

    @Test("eids round-trip preserves structure")
    func eidsRoundTrip() throws {
        let response = try FetchResponse.parse(Self.fullJson, receivedAt: Self.receivedAt)
        #expect(response.eids.count == 2)

        let id5idBytes = try #require(response.eids["id5id"])
        let id5id = try #require(
            try JSONSerialization.jsonObject(with: id5idBytes) as? [String: Any]
        )
        #expect(id5id["source"] as? String == "id5-sync.com")

        let uids = try #require(id5id["uids"] as? [[String: Any]])
        #expect(uids.first?["id"] as? String == "u1")
        #expect(uids.first?["atype"] as? Int == 1)
    }

    @Test("expiresAt uses cache_control when present")
    func expiresAtWithCacheControl() throws {
        let response = try FetchResponse.parse(Self.fullJson, receivedAt: Self.receivedAt)
        #expect(response.expiresAt.timeIntervalSince1970 == 1_003_600)
    }

    @Test("expiresAt falls back to 2h default")
    func expiresAtDefault() throws {
        let json = Data("""
        { "universal_uid": "u", "signature": "s" }
        """.utf8)
        let response = try FetchResponse.parse(json, receivedAt: Self.receivedAt)
        #expect(response.expiresAt.timeIntervalSince1970 == 1_007_200)
    }

    @Test("isValid is false when universal_uid is empty")
    func invalidWhenEmpty() throws {
        let json = Data("""
        { "universal_uid": "", "signature": "s" }
        """.utf8)
        let response = try FetchResponse.parse(json, receivedAt: Self.receivedAt)
        #expect(!response.isValid)
    }

    @Test("rawData is preserved verbatim")
    func rawDataPreserved() throws {
        let response = try FetchResponse.parse(Self.fullJson, receivedAt: Self.receivedAt)
        #expect(response.rawData == Self.fullJson)
    }
}
