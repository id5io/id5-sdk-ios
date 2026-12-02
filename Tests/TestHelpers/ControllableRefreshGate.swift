import Foundation
import ID5SDKCore

/// `RefreshGate` whose allowed/blocked transitions are driven by the test.
/// Set `preAllow = true` before `provider.start()` to start in the allowed state;
/// otherwise the gate stays blocked until `allow()` is called.
public final class ControllableRefreshGate: RefreshGate, @unchecked Sendable {

    private let lock = NSLock()
    private weak var listener: (any RefreshGateListener)?
    public var preAllow: Bool = false

    public init(preAllow: Bool = false) {
        self.preAllow = preAllow
    }

    public func register(_ listener: any RefreshGateListener) {
        lock.lock()
        self.listener = listener
        let initiallyAllow = preAllow
        lock.unlock()
        if initiallyAllow {
            listener.onRefreshAllowed()
        } else {
            listener.onRefreshBlocked()
        }
    }

    public func release() {
        lock.lock(); defer { lock.unlock() }
        listener = nil
    }

    public func allow() {
        lock.lock(); let listener = self.listener; lock.unlock()
        listener?.onRefreshAllowed()
    }

    public func block() {
        lock.lock(); let listener = self.listener; lock.unlock()
        listener?.onRefreshBlocked()
    }
}
