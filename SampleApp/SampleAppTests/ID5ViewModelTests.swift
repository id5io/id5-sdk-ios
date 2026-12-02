import Testing
import Foundation
@testable import ID5SDKCore
@testable import SampleApp

private final class StubProvider: ID5IdProvider {
    var recentId5Id: ID5Id?
    var refreshCalls = 0
    var removeCalls = 0
    weak var listener: ID5IdListener?

    func addListener(_ listener: ID5IdListener) {
        self.listener = listener
    }

    func addListener(_ listener: ID5IdListener, executeOn queue: DispatchQueue) {
        self.listener = listener
    }

    func removeListener(_ listener: ID5IdListener) {
        removeCalls += 1
        if self.listener === listener { self.listener = nil }
    }

    func refreshNow() { refreshCalls += 1 }

    func stop() { listener = nil }

    // Synchronous test hooks — drive the listener directly.
    func emitReady(_ id: ID5Id)        { listener?.onId5IdReady(id) }
    func emitError(_ error: Error)     { listener?.onError(error) }
    func emitNoId(_ reason: NoIdReason) { listener?.onNoId(reason) }
}

private func sampleId(_ userId: String = "u1") -> ID5Id {
    ID5Id(
        userId: userId,
        signature: "sig",
        isFromCache: false,
        createdAt: .now,
        fetchedAt: .now,
        expiresAt: .now.addingTimeInterval(3600)
    )
}

@Suite("ID5ViewModel — IdReadiness state")
@MainActor
struct ID5ViewModelTests {

    @Test("state starts as .waiting")
    func startsWaiting() {
        let vm = ID5ViewModel(provider: StubProvider())
        guard case .waiting = vm.state else {
            Issue.record("expected .waiting, got \(vm.state)")
            return
        }
    }

    @Test("onId5IdReady -> .ready(id)")
    func ready() {
        let stub = StubProvider()
        let vm = ID5ViewModel(provider: stub)

        stub.emitReady(sampleId("abc"))

        guard case .ready(let id) = vm.state else {
            Issue.record("expected .ready, got \(vm.state)")
            return
        }
        #expect(id.userId == "abc")
    }

    @Test("onNoId -> .noId(reason)")
    func noId() {
        let stub = StubProvider()
        let vm = ID5ViewModel(provider: stub)

        stub.emitNoId(.noConsent)

        guard case .noId(let reason) = vm.state else {
            Issue.record("expected .noId, got \(vm.state)")
            return
        }
        #expect(reason == .noConsent)
    }

    @Test("onError -> .error with non-empty message")
    func error() {
        struct Boom: Error {}
        let stub = StubProvider()
        let vm = ID5ViewModel(provider: stub)

        stub.emitError(Boom())

        guard case .error(let message) = vm.state else {
            Issue.record("expected .error, got \(vm.state)")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test("refresh delegates to provider.refreshNow")
    func refreshDelegates() {
        let stub = StubProvider()
        let vm = ID5ViewModel(provider: stub)

        vm.refresh()
        vm.refresh()

        #expect(stub.refreshCalls == 2)
    }

    @Test("refresh resets state to .waiting after a previous .ready")
    func refreshResetsState() {
        let stub = StubProvider()
        let vm = ID5ViewModel(provider: stub)
        stub.emitReady(sampleId("abc"))

        vm.refresh()

        guard case .waiting = vm.state else {
            Issue.record("expected .waiting after refresh, got \(vm.state)")
            return
        }
    }

    @Test("deinit calls provider.removeListener")
    func deinitDetaches() {
        let stub = StubProvider()
        do { _ = ID5ViewModel(provider: stub) }
        #expect(stub.removeCalls == 1)
    }
}
