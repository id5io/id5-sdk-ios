#if Prebid && canImport(PrebidMobile)
import Foundation
import Testing
import ID5SDKCore
import PrebidMobile
@testable import ID5SDKPrebidAdapter

@Suite("ID5Prebid", .serialized)
struct ID5PrebidTests {

    @Test("EIDs of the registered provider are in the Prebid extended IDs")
    func registerAddsEids() throws {
        let provider = StubID5IdProvider(sources: ["id5id": "id5-sync.com", "euid": "euid.example"])
        ID5Prebid.register(provider)
        defer { ID5Prebid.unregister() }

        let extendedIds = prebidExtendedIds(from: ["id5-sync.com", "euid.example"])

        #expect(extendedIds.map(\.source) == ["id5-sync.com", "euid.example"])
        let id5Eid = try #require(extendedIds.first)
        let uids = try #require(id5Eid.toJSONDictionary()["uids"] as? [[String: Any]])
        #expect(uids.first?["id"] as? String == "ID5*abc")
    }

    @Test("ID5 ID delivered after registration is picked up")
    func readsCurrentId() {
        let provider = StubID5IdProvider(sources: [:])
        ID5Prebid.register(provider)
        defer { ID5Prebid.unregister() }
        #expect(prebidExtendedIds(from: ["id5-sync.com"]).isEmpty)

        provider.setSources(["id5id": "id5-sync.com"])

        #expect(prebidExtendedIds(from: ["id5-sync.com"]).count == 1)
    }

    @Test("provider without an ID5 ID adds nothing")
    func noId() {
        let provider = StubID5IdProvider(sources: nil)
        ID5Prebid.register(provider)
        defer { ID5Prebid.unregister() }

        #expect(prebidExtendedIds(from: ["id5-sync.com"]).isEmpty)
    }

    @Test("unregister removes the ID5 EIDs")
    func unregisterRemovesEids() {
        ID5Prebid.register(StubID5IdProvider(sources: ["id5id": "id5-sync.com"]))

        ID5Prebid.unregister()

        #expect(prebidExtendedIds(from: ["id5-sync.com"]).isEmpty)
    }

    @Test("unregister with nothing registered does nothing")
    func unregisterWithoutRegistration() {
        ID5Prebid.unregister()

        #expect(prebidExtendedIds(from: ["id5-sync.com"]).isEmpty)
    }

    @Test("register replaces the provider of an earlier call")
    func registerReplacesProvider() {
        ID5Prebid.register(StubID5IdProvider(sources: ["id5id": "first.example"]))
        ID5Prebid.register(StubID5IdProvider(sources: ["id5id": "second.example"]))
        defer { ID5Prebid.unregister() }

        let extendedIds = prebidExtendedIds(from: ["first.example", "second.example"])

        #expect(extendedIds.map(\.source) == ["second.example"])
    }

    private func prebidExtendedIds(from sources: Set<String>) -> [ExtendedId] {
        Targeting.shared.getExtendedIds().filter { sources.contains($0.source) }
    }
}

private final class StubID5IdProvider: ID5IdProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var sources: [String: String]?

    /// `sources` maps an EID name to the `source` of its payload; `nil` means no ID5 ID.
    init(sources: [String: String]?) {
        self.sources = sources
    }

    func setSources(_ sources: [String: String]?) {
        lock.lock()
        defer { lock.unlock() }
        self.sources = sources
    }

    var recentId5Id: ID5Id? {
        lock.lock()
        defer { lock.unlock() }
        guard let sources else { return nil }
        return ID5Id(
            userId: "ID5*abc",
            signature: "ID5_signature",
            isFromCache: false,
            createdAt: Date(timeIntervalSince1970: 0),
            fetchedAt: Date(timeIntervalSince1970: 0),
            expiresAt: Date(timeIntervalSince1970: 0),
            eids: sources.mapValues { source in
                Data("{\"source\":\"\(source)\",\"uids\":[{\"id\":\"ID5*abc\",\"atype\":1}]}".utf8)
            }
        )
    }

    func addListener(_ listener: ID5IdListener) {}

    func addListener(_ listener: ID5IdListener, executeOn: DispatchQueue) {}

    func removeListener(_ listener: ID5IdListener) {}

    func refreshNow() {}

    func stop() {}
}
#endif
