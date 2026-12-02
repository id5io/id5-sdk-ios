import Foundation

/// Integrator-supplied signal that tells the SDK *when* it is allowed to fire a scheduled
/// refresh. The SDK does not observe app lifecycle on its own; the host app decides what
/// counts as "foreground/active" for its product and reports it through the gate.
///
/// Used only with ``RefreshStrategy/scheduledAuto(_:)``. Other strategies do not consult a
/// gate. ``ID5IdProvider/refreshNow()`` bypasses the gate (manual user action is always
/// allowed).
///
/// ### Lifecycle
///
/// 1. The SDK calls ``register(_:)`` once with its internal listener when the provider starts.
///    The implementation **must** call the listener synchronously inside `register(_:)` to
///    report the initial state, then call it asynchronously on every transition.
/// 2. The integrator's gate calls ``RefreshGateListener/onRefreshAllowed()`` and
///    ``RefreshGateListener/onRefreshBlocked()`` whenever its underlying signal flips.
/// 3. On provider shutdown the SDK calls ``release()``. The gate must drop its reference to
///    the listener and stop emitting events.
///
/// Listener callbacks may come from any thread; the SDK serialises them internally.
public protocol RefreshGate: Sendable {
    /// Called once when the provider starts. Report the initial state synchronously before
    /// returning, then asynchronously on every transition. Called from the SDK's worker
    /// queue.
    func register(_ listener: any RefreshGateListener)

    /// Called once from ``ID5IdProvider/stop()``. Detach any observers, stop emitting events.
    func release()
}

/// Callbacks delivered by a ``RefreshGate`` to the SDK. The gate must hold this reference
/// weakly.
public protocol RefreshGateListener: AnyObject, Sendable {
    /// Refreshes are currently allowed. A pending scheduled refresh whose `expiresAt` has
    /// passed fires immediately.
    func onRefreshAllowed()

    /// Refreshes are currently blocked. Any pending scheduled refresh is cancelled until the
    /// gate allows again.
    func onRefreshBlocked()
}

/// Built-in ``RefreshGate`` factories.
public enum RefreshGates {

    /// Gate that always reports "allowed"; refreshes fire on the schedule with no
    /// integrator-driven suspension. Suitable for kiosk / headless / always-on integrations
    /// where there is no foreground/background distinction.
    public static func unrestricted() -> any RefreshGate {
        return UnrestrictedRefreshGate()
    }
}

internal final class UnrestrictedRefreshGate: RefreshGate, @unchecked Sendable {
    private let lock = NSLock()
    private weak var listener: (any RefreshGateListener)?

    func register(_ listener: any RefreshGateListener) {
        lock.lock()
        self.listener = listener
        lock.unlock()
        listener.onRefreshAllowed()
    }

    func release() {
        lock.lock(); defer { lock.unlock() }
        listener = nil
    }
}
