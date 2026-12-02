import Foundation
import Testing
@testable import ID5SDKCore
import TestHelpers

@Suite("EID passthrough", .serialized)
struct EidIntegrationTests {

    @Test("passes through the id5 EID")
    func shouldPassThroughId5Eid() async throws {
        let fixture = IntegrationTestFixture()
        var body = FetchResponseBody()
        body.universalUid = "eid-uid"
        body.signature = "eid-sig"
        body.ids = [
            "id5id": [
                "source": "id5-sync.com",
                "uid": "ID5-abc123",
                "ext": [
                    "linkType": 2,
                    "abTestingControlGroup": false,
                    "pba": "g1h2i3j4k5"
                ]
            ]
        ]
        fixture.fetch.stubSuccess(body)

        let id = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .gdprNotApplicable)

        let id5Eid = try decodeEid(id, key: "id5id")
        #expect(id5Eid["source"] as? String == "id5-sync.com")
        #expect(id5Eid["uid"] as? String == "ID5-abc123")
        let ext = try #require(id5Eid["ext"] as? [String: Any])
        #expect(ext["linkType"] as? Int == 2)
        #expect(ext["abTestingControlGroup"] as? Bool == false)
        #expect(ext["pba"] as? String == "g1h2i3j4k5")
    }

    @Test("passes through third-party EIDs alongside id5id")
    func shouldPassThroughThirdPartyEid() async throws {
        let fixture = IntegrationTestFixture()
        var body = FetchResponseBody()
        body.universalUid = "eid-uid"
        body.signature = "eid-sig"
        body.ids = [
            "id5id": [
                "source": "id5-sync.com",
                "uid": "ID5-always-present",
                "ext": ["linkType": 1, "pba": "a1b2c3d4e5"]
            ],
            "otherEid": [
                "source": "other-eid.com",
                "uid": "other-xyz789",
                "ext": ["version": "2.1", "provider": "other"]
            ]
        ]
        fixture.fetch.stubSuccess(body)

        let id = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .gdprNotApplicable)

        let id5Eid = try decodeEid(id, key: "id5id")
        #expect(id5Eid["source"] as? String == "id5-sync.com")
        #expect(id5Eid["uid"] as? String == "ID5-always-present")
        let id5Ext = try #require(id5Eid["ext"] as? [String: Any])
        #expect(id5Ext["linkType"] as? Int == 1)
        #expect(id5Ext["pba"] as? String == "a1b2c3d4e5")

        let otherEid = try decodeEid(id, key: "otherEid")
        #expect(otherEid["source"] as? String == "other-eid.com")
        #expect(otherEid["uid"] as? String == "other-xyz789")
        let otherExt = try #require(otherEid["ext"] as? [String: Any])
        #expect(otherExt["version"] as? String == "2.1")
        #expect(otherExt["provider"] as? String == "other")
    }

    @Test("preserves EIDs when serving from cache")
    func shouldPreserveEidsFromCache() async throws {
        let fixture = IntegrationTestFixture()
        var body = FetchResponseBody()
        body.universalUid = "cached-eid-uid"
        body.signature = "cached-eid-sig"
        body.ids = [
            "id5id": [
                "source": "id5-sync.com",
                "uid": "ID5-cached",
                "ext": ["linkType": 1, "abTestingControlGroup": true]
            ],
            "otherEid": [
                "source": "other-eid.com",
                "uid": "other-cached",
                "ext": ["version": "3.0"]
            ]
        ]
        fixture.fetch.stubSuccess(body)
        _ = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)
        let requestsAfterFirst = fixture.fetch.requests.count

        let cached = try await fixture.reInitAndAwaitId(fixture.defaultConfig(), consent: .testGdprConsentGranted)

        #expect(cached.isFromCache == true)
        #expect(fixture.fetch.requests.count == requestsAfterFirst)

        let id5Eid = try decodeEid(cached, key: "id5id")
        #expect(id5Eid["source"] as? String == "id5-sync.com")
        #expect(id5Eid["uid"] as? String == "ID5-cached")
        let ext = try #require(id5Eid["ext"] as? [String: Any])
        #expect(ext["linkType"] as? Int == 1)
        #expect(ext["abTestingControlGroup"] as? Bool == true)

        let otherEid = try decodeEid(cached, key: "otherEid")
        #expect(otherEid["uid"] as? String == "other-cached")
        let otherExt = try #require(otherEid["ext"] as? [String: Any])
        #expect(otherExt["version"] as? String == "3.0")
    }

    private func decodeEid(_ id: ID5Id, key: String) throws -> [String: Any] {
        let raw = try #require(id.eids[key])
        return try #require(try JSONSerialization.jsonObject(with: raw) as? [String: Any])
    }
}
