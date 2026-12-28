import Testing
import Foundation
import TestHelpers
@testable import ID5SDKCore

@Suite("DefaultID5IdProvider — listener registry")
struct DefaultID5IdProviderListenerTests {

    private struct DummyError: Error {}

    let workQueue = DispatchQueue(label: "test.provider.work")
    let callbackQueue = DispatchQueue(label: "test.provider.callback")
    let provider: DefaultID5IdProvider

    init() {
        self.provider = DefaultID5IdProvider(
            config: ProviderConfig(partner: PartnerConfig(partnerId: 1)),
            fetcher: NeverCallAssertingFetcher(),
            cache: RecordingCache(),
            attStatusProvider: ConstantATTStatusProvider(status: .authorized),
            workQueue: workQueue,
            defaultCallbackQueue: callbackQueue
        )
    }

    @Test("deliver(.id) notifies all listeners")
    func deliverIdNotifies() {
        let listener1 = CapturingListener()
        let listener2 = CapturingListener()
        provider.addListener(listener1)
        provider.addListener(listener2)

        provider.deliver(.id(sampleId("a"), Consent()))
        flush()

        #expect(listener1.ids.map(\.userId) == ["a"])
        #expect(listener2.ids.map(\.userId) == ["a"])
    }

    @Test("deliver(.noId) reaches the right callback")
    func deliverNoId() {
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.deliver(.noId(.noConsent))

        flush()

        #expect(listener.noIds == [.noConsent])
    }

    @Test("deliver(.error) reaches the right callback")
    func deliverError() {
        let listener = CapturingListener()
        provider.addListener(listener)

        provider.deliver(.error(DummyError()))
        flush()

        #expect(listener.errors.count == 1)
    }

    @Test("addListener replays the last delivered state — including error")
    func replayCoversAllStates() {
        provider.deliver(.error(DummyError()))
        flush()

        let late = CapturingListener()
        provider.addListener(late)
        flush()

        #expect(late.errors.count == 1)
        #expect(late.ids.isEmpty)
    }

    @Test("addListener does not emit when nothing has been delivered")
    func noReplayWhenEmpty() {
        let listener = CapturingListener()
        provider.addListener(listener)
        flush()

        #expect(listener.ids.isEmpty && listener.errors.isEmpty && listener.noIds.isEmpty)
    }

    @Test("removeListener silences further deliveries")
    func removeSilences() {
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.removeListener(listener)

        provider.deliver(.id(sampleId(), Consent()))
        flush()

        #expect(listener.ids.isEmpty)
    }

    @Test("stop removes all listeners")
    func stopClears() {
        let listener = CapturingListener()
        provider.addListener(listener)
        provider.stop()

        provider.deliver(.id(sampleId(), Consent()))
        flush()

        #expect(listener.ids.isEmpty)
    }

    @Test("stop clears recentId5Id and lastDeliveredState — late listener gets no replay")
    func stopClearsState() {
        provider.deliver(.id(sampleId("zzz"), Consent()))
        flush()
        #expect(provider.recentId5Id?.userId == "zzz")

        provider.stop()
        flush()

        #expect(provider.recentId5Id == nil)

        let late = CapturingListener()
        provider.addListener(late)
        flush()

        #expect(late.ids.isEmpty)
        #expect(late.noIds.isEmpty)
        #expect(late.errors.isEmpty)
    }

    @Test("stop is idempotent")
    func stopIdempotent() {
        provider.deliver(.id(sampleId(), Consent()))
        flush()

        provider.stop()
        provider.stop()
        provider.stop()
        flush()

        #expect(provider.recentId5Id == nil)
    }

    @Test("deliver after stop is a no-op")
    func deliverAfterStopIgnored() {
        provider.stop()
        flush()

        provider.deliver(.id(sampleId("after-stop"), Consent()))
        flush()

        #expect(provider.recentId5Id == nil)
    }

    @Test("recentId5Id is nil before any successful delivery")
    func recentNilWhenNoSuccess() {
        provider.deliver(.error(DummyError()))
        flush()

        #expect(provider.recentId5Id == nil)
    }

    @Test("recentId5Id is no more available when noId has been delivered")
    func recentNilAfterNoId() {
        provider.deliver(.id(sampleId("xyz"), Consent()))
        flush()

        #expect(provider.recentId5Id?.userId == "xyz")

        provider.deliver(.noId(.noConsent))
        flush()

        #expect(provider.recentId5Id == nil)
    }

    @Test("last recentId5Id is available when error has occured")
    func recentAvailaableAfterError() {
        provider.deliver(.id(sampleId("xyz"), Consent()))
        flush()

        #expect(provider.recentId5Id?.userId == "xyz")

        provider.deliver(.error(DummyError()))
        flush()

        #expect(provider.recentId5Id?.userId == "xyz")
    }

    @Test("recentId5Id does not wait for the work queue")
    func recentDoesNotWaitForWorkQueue() {
        provider.deliver(.id(sampleId("xyz"), Consent()))
        flush()

        workQueue.suspend()
        // Read off the test thread, so that a blocking read fails the test instead of hanging it.
        let read = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { [provider] in
            _ = provider.recentId5Id
            read.signal()
        }
        let result = read.wait(timeout: .now() + 5)
        workQueue.resume()

        #expect(result == .success)
    }

    @Test("recentId5Id can be read from code running on the work queue")
    func recentReadOnWorkQueue() {
        provider.deliver(.id(sampleId("xyz"), Consent()))

        let id = workQueue.sync { provider.recentId5Id }

        #expect(id?.userId == "xyz")
    }

    @Test("stop clears recentId5Id at once and a delivery queued before it does not bring it back")
    func stopClearsRecentSynchronously() {
        provider.deliver(.id(sampleId("first"), Consent()))
        flush()

        workQueue.suspend()
        provider.deliver(.id(sampleId("queued"), Consent()))
        final class Probe: @unchecked Sendable { var id: ID5Id? }
        let afterQueuedDelivery = Probe()
        workQueue.async { [provider] in afterQueuedDelivery.id = provider.recentId5Id }
        provider.stop()
        let afterStop = provider.recentId5Id
        workQueue.resume()
        flush()

        #expect(afterStop == nil)
        #expect(afterQueuedDelivery.id == nil)
    }

    @Test("listener registered with custom queue is called back on that queue")
    func customCallbackQueue() {
        let customQueue = DispatchQueue(label: "test.custom.cb")
        let key = DispatchSpecificKey<Bool>()
        customQueue.setSpecific(key: key, value: true)

        final class QueueProbe: ID5IdListener {
            let key: DispatchSpecificKey<Bool>
            var onCustomQueue = false
            init(_ key: DispatchSpecificKey<Bool>) { self.key = key }
            func onId5IdReady(_ id5id: ID5Id) {
                self.onCustomQueue = DispatchQueue.getSpecific(key: key) ?? false
            }
            func onError(_ error: Error) {}
            func onNoId(_ reason: NoIdReason) {}
        }

        let probe = QueueProbe(key)
        provider.addListener(probe, executeOn: customQueue)

        provider.deliver(.id(sampleId(), Consent()))
        workQueue.sync {}
        customQueue.sync {}

        #expect(probe.onCustomQueue)
    }

    @Test("listeners are kept weakly")
    func weakHold() {
        weak var weakListener: CapturingListener?
        do {
            let listener = CapturingListener()
            weakListener = listener
            provider.addListener(listener)
            flush()
            #expect(weakListener != nil)
        }

        // provider doesn't block removal
        #expect(weakListener == nil)
    }

    /// Drain the provider's pipeline: first wait for the work queue to finish
    /// any pending mutations, then for the callback queue to deliver them.
    private func flush() {
        workQueue.sync {}
        callbackQueue.sync {}
    }

    private func sampleId(_ uid: String = "u1") -> ID5Id {
        ID5Id(
            userId: uid,
            signature: "sig",
            isFromCache: false,
            createdAt: .now,
            fetchedAt: .now,
            expiresAt: .now.addingTimeInterval(3600)
        )
    }
}
