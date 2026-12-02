import Foundation

/// How the provider keeps the ID5 ID fresh after the initial fetch.
///
/// All three strategies fetch once on ``ID5SDK/initialize(config:)`` (subject to consent and
/// cache rules); they differ in what happens **after** the first delivery. Pick the one that
/// matches the host's runtime.
public enum RefreshStrategy: Sendable {

    /// Fetch once on start when the cache is stale, then idle. ``ID5IdProvider/refreshNow()``
    /// is the only way to refresh after that. The provider stays alive (manual refresh still
    /// works); no timers, no on-read side effects. Suitable for short-lived sessions or for
    /// apps that explicitly drive refreshes from lifecycle events of their own.
    case onStartOnly

    /// After every successful fetch, schedule the next refresh at the response's `expiresAt`.
    /// The integrator-supplied ``RefreshGate`` decides whether the scheduled refresh is
    /// allowed to fire (typically: only while the app is foreground/active).
    /// ``ID5IdProvider/refreshNow()`` bypasses the gate.
    ///
    /// Suitable for long-running apps that need the ID to stay fresh in the background while
    /// the app is active.
    case scheduledAuto(any RefreshGate)

    /// No timer. Every read of ``ID5IdProvider/recentId5Id`` past `expiresAt` returns the
    /// cached value immediately **and** triggers an asynchronous refresh in the background
    /// (deduplicated if one is already in flight). The next read sees the refreshed value.
    /// Self-throttled to at most one refresh per 30 seconds.
    ///
    /// Suitable for apps that read the ID rarely and would prefer not to maintain a timer at
    /// all.
    case onIdAccess
}
