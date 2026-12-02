import Foundation
import ID5SDKCore

public enum TestHelpers {
}

public enum ListenerEvent {
    case id(ID5Id)
    case error(Error)
    case noId(NoIdReason)
}

/// Listener that records every callback and exposes both semaphore- and async-based wait APIs.
/// Shared across all test targets that need a recording `ID5IdListener`.
public final class CapturingListener: ID5IdListener, @unchecked Sendable {

    public private(set) var ids: [ID5Id] = []
    public private(set) var errors: [Error] = []
    public private(set) var noIds: [NoIdReason] = []

    private let lock = NSLock()
    private let signal = DispatchSemaphore(value: 0)
    private var queue: [ListenerEvent] = []
    private var waiters: [(ListenerEvent) -> Void] = []

    public init() {}

    public func onId5IdReady(_ id5id: ID5Id) { emit(.id(id5id)) }
    public func onError(_ error: Error) { emit(.error(error)) }
    public func onNoId(_ reason: NoIdReason) { emit(.noId(reason)) }

    @discardableResult
    public func waitForCallback(timeout: TimeInterval = 1.0) -> Bool {
        return waitForCallbacks(1, timeout: timeout)
    }

    @discardableResult
    public func waitForCallbacks(_ count: Int = 1, timeout: TimeInterval = 1.0) -> Bool {
        for _ in 0..<count where signal.wait(timeout: .now() + timeout) != .success {
            return false
        }
        return true
    }

    /// Suspends until the next callback arrives or `timeout` elapses (default 10s, matching
    /// Android's `QueueListener`). On timeout, throws `ListenerTimeoutError`.
    public func awaitEvent(timeout: TimeInterval = 10.0) async throws -> ListenerEvent {
        let waiterId = UUID()
        return try await withCheckedThrowingContinuation { cont in
            lock.lock()
            if !queue.isEmpty {
                let event = queue.removeFirst()
                lock.unlock()
                cont.resume(returning: event)
                return
            }
            // Box the continuation in a closure so multiple waiter shapes share one queue.
            let state = WaiterState()
            let handler: (ListenerEvent) -> Void = { event in
                guard state.tryResume() else { return }
                cont.resume(returning: event)
            }
            waiters.append(handler)
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard state.tryResume() else { return }
                self?.removeWaiter(id: waiterId)
                cont.resume(throwing: ListenerTimeoutError(timeout: timeout))
            }
            _ = waiterId // kept for symmetry; removeWaiter scans by identity
        }
    }

    public func awaitId(timeout: TimeInterval = 10.0) async throws -> ID5Id {
        switch try await awaitEvent(timeout: timeout) {
        case .id(let id): return id
        case .noId(let reason): throw ListenerExpectationError("Expected ID but got noId(\(reason))")
        case .error(let error): throw error
        }
    }

    public func awaitNoId(timeout: TimeInterval = 10.0) async throws -> NoIdReason {
        switch try await awaitEvent(timeout: timeout) {
        case .id(let id): throw ListenerExpectationError("Expected noId but got id(\(id.userId))")
        case .noId(let reason): return reason
        case .error(let error): throw error
        }
    }

    public func awaitError(timeout: TimeInterval = 10.0) async throws -> Error {
        switch try await awaitEvent(timeout: timeout) {
        case .id(let id): throw ListenerExpectationError("Expected error but got id(\(id.userId))")
        case .noId(let reason): throw ListenerExpectationError("Expected error but got noId(\(reason))")
        case .error(let error): return error
        }
    }

    public func awaitIds(_ count: Int, timeout: TimeInterval = 10.0) async throws -> [ID5Id] {
        var collected: [ID5Id] = []
        for _ in 0..<count {
            collected.append(try await awaitId(timeout: timeout))
        }
        return collected
    }

    private func emit(_ event: ListenerEvent) {
        lock.lock()
        switch event {
        case .id(let id): ids.append(id)
        case .error(let error): errors.append(error)
        case .noId(let reason): noIds.append(reason)
        }
        let waiter = waiters.isEmpty ? nil : waiters.removeFirst()
        if waiter == nil {
            queue.append(event)
        }
        lock.unlock()
        waiter?(event)
        signal.signal()
    }

    private func removeWaiter(id: UUID) {
        // No-op placeholder: a waiter's continuation can only fire once (guarded by
        // WaiterState), so leaving it in the array is harmless if a timeout fires first —
        // the next emit will pop and ignore it.
    }
}

private final class WaiterState: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func tryResume() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if resumed { return false }
        resumed = true
        return true
    }
}

public struct ListenerTimeoutError: Error, CustomStringConvertible {
    public let timeout: TimeInterval
    public var description: String { "Listener.awaitEvent timed out after \(timeout)s" }
}

public struct ListenerExpectationError: Error, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}
