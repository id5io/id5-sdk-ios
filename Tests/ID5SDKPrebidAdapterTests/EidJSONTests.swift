import Foundation
import Testing
import ID5SDKCore
@testable import ID5SDKPrebidAdapter

@Suite("EidJSON")
struct EidJSONTests {

    @Test("no ID5 ID gives no EIDs")
    func noId() {
        #expect(EidJSON.objects(of: nil).isEmpty)
    }

    @Test("ID5 ID without EIDs gives no EIDs")
    func noEids() {
        #expect(EidJSON.objects(of: id5Id(eids: [:])).isEmpty)
    }

    @Test("EID payload is passed through unchanged")
    func passThrough() throws {
        let payload = """
        {"source":"id5-sync.com","uids":[{"id":"ID5*abc","atype":1,"ext":{"linkType":2}}],"mm":5}
        """
        let objects = EidJSON.objects(of: id5Id(eids: ["id5id": payload]))

        #expect(objects.count == 1)
        let object = try #require(objects.first)
        #expect(NSDictionary(dictionary: object) == NSDictionary(dictionary: try jsonObject(payload)))
    }

    @Test("id5id comes first, the other EIDs follow ordered by name")
    func ordering() {
        let objects = EidJSON.objects(
            of: id5Id(
                eids: [
                    "gpid": eid(source: "gpid.example"),
                    "euid": eid(source: "euid.example"),
                    "id5id": eid(source: "id5-sync.com"),
                    "a": eid(source: "a.example"),
                ]
            )
        )

        #expect(sources(objects) == ["id5-sync.com", "a.example", "euid.example", "gpid.example"])
    }

    @Test(
        "EID that cannot be sent is skipped",
        arguments: [
            "not json",
            "[1,2,3]",
            "\"text\"",
            "{\"uids\":[{\"id\":\"x\"}]}",
            "{\"source\":\"\",\"uids\":[]}",
            "{\"source\":7,\"uids\":[]}",
        ]
    )
    func skipsInvalid(payload: String) {
        let objects = EidJSON.objects(
            of: id5Id(
                eids: [
                    "broken": payload,
                    "id5id": eid(source: "id5-sync.com"),
                ]
            )
        )

        #expect(sources(objects) == ["id5-sync.com"])
    }

    private func id5Id(eids: [String: String]) -> ID5Id {
        ID5Id(
            userId: "ID5*abc",
            signature: "ID5_signature",
            isFromCache: false,
            createdAt: Date(timeIntervalSince1970: 0),
            fetchedAt: Date(timeIntervalSince1970: 0),
            expiresAt: Date(timeIntervalSince1970: 0),
            eids: eids.mapValues { Data($0.utf8) }
        )
    }

    private func eid(source: String) -> String {
        "{\"source\":\"\(source)\",\"uids\":[{\"id\":\"ID5*abc\",\"atype\":1}]}"
    }

    private func jsonObject(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    private func sources(_ objects: [[String: Any]]) -> [String] {
        objects.compactMap { $0["source"] as? String }
    }
}
