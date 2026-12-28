import Foundation

/// Entry point for the ID5 Mobile SDK.
///
/// The SDK delivers the ID5 ID to a host app through a single global ``ID5IdProvider``. Call
/// ``initialize(config:)`` once per process (typically in `application(_:didFinishLaunchingWithOptions:)`
/// or the SwiftUI `App`'s `init()`), then read the ID via ``ID5IdProviders/shared``, either
/// by attaching an ``ID5IdListener`` or by reading ``ID5IdProvider/recentId5Id``.
///
/// `initialize(config:)` returns immediately. Consent polling, ATT polling, the fetch, cache
/// I/O and timer scheduling all happen on the SDK's own queues; no host queue is blocked.
///
/// ### Initialisation
///
/// ```swift
/// let partner = PartnerConfig(partnerId: 173)
/// let config = ProviderConfig(partner: partner)
/// ID5SDK.initialize(config: config)
/// ```
///
/// Initialisation is one-shot: subsequent calls return the existing provider and ignore the
/// new configuration. To replace the configuration (e.g. picking up new signals after login),
/// call ``reset()`` first and then `initialize(config:)` again.
///
/// ### Gotchas
///
/// - The SDK waits for the host CMP to publish a complete IAB consent snapshot before it
///   fetches. Integrate the CMP before `ID5SDK.initialize(config:)`.
/// - Listeners are held weakly; retain a strong reference (a property, not a local).
/// - Listener callbacks run on the SDK's `io.id5.sdk.provider.callback` queue by default;
///   pass an `executeOn:` queue to ``ID5IdProvider/addListener(_:executeOn:)`` to dispatch
///   elsewhere.
public enum ID5SDK {

    private static let traceLock = NSLock()
    private static var _traceEnabled = false

    /// When `true`, each outgoing fetch includes `_trace=true` in the request payload, which
    /// makes the server return a verbose response useful when ID5 support is diagnosing an
    /// issue. Default `false`. Thread-safe; can be toggled at any time from any thread. Leave
    /// off in production.
    public static var traceEnabled: Bool {
        get {
            traceLock.lock(); defer { traceLock.unlock() }
            return _traceEnabled
        }
        set {
            traceLock.lock(); defer { traceLock.unlock() }
            _traceEnabled = newValue
        }
    }

    /// Initialises the global ``ID5IdProvider`` with the supplied configuration.
    ///
    /// One-shot per process: if a provider already exists (including a stopped one), the call
    /// is logged as a warning and `config` is ignored. Use ``reset()`` to replace the existing
    /// provider.
    ///
    /// Returns immediately; the fetch happens asynchronously on the SDK's worker queue.
    ///
    /// - Parameter config: Provider configuration. See ``ProviderConfig``.
    /// - Returns: The global provider, also accessible via ``ID5IdProviders/shared``.
    ///   The return value can be ignored (`@discardableResult`).
    @discardableResult
    public static func initialize(config: ProviderConfig) -> any ID5IdProvider {
        return ID5IdProviders.initializeShared(config)
    }

    /// Stops the current provider and clears the global reference so the next call to
    /// ``initialize(config:)`` creates a fresh provider.
    ///
    /// Idempotent and safe to call when no provider is initialised. Production apps typically
    /// initialise once per process and let the OS reclaim resources on process death; `reset()`
    /// is used mainly in tests and in narrow configuration-change scenarios (e.g. swapping
    /// signals after the user logs in).
    public static func reset() {
        ID5IdProviders.resetShared()
    }

    // swiftlint:disable:next todo
    // TODO: must be set/validated on CI/CD during release
    /// Runtime version of the SDK. Sent on every fetch as `originVersion`.
    public static let version = "0.1.0"
}

/// The SDK's view of the ID5 ID for the host app.
///
/// One global instance per process, accessible via ``ID5IdProviders/shared`` after
/// ``ID5SDK/initialize(config:)``. Survives configuration changes; lifecycle is bound to the
/// process unless ``stop()`` or ``ID5SDK/reset()`` is called.
public protocol ID5IdProvider: AnyObject {

    /// Most recently delivered ID, or `nil` if no outcome has been delivered yet (consent
    /// still pending, ATT still pending, fetch in flight, or ``stop()`` has been called).
    ///
    /// Snapshot read: returns immediately and is safe to call from any thread, including the
    /// main thread. Prefer ``addListener(_:)`` to be notified when the value arrives.
    /// Under ``RefreshStrategy/onIdAccess`` a stale read also triggers an asynchronous
    /// refresh in the background; subsequent reads see the refreshed value.
    var recentId5Id: ID5Id? { get }

    /// Subscribes a listener for ID deliveries, no-id outcomes, and errors. Replays the
    /// most recent outcome immediately if one has already been delivered.
    ///
    /// The SDK holds listeners weakly. Retain a strong reference (a property, not a local)
    /// for as long as you want callbacks. Callbacks run on the SDK's
    /// `io.id5.sdk.provider.callback` serial DispatchQueue.
    func addListener(_ listener: ID5IdListener)

    /// Same as ``addListener(_:)``, but callbacks are dispatched to `executeOn` instead of
    /// the SDK's default callback queue. Use `.main` to receive callbacks on the main queue.
    func addListener(_ listener: ID5IdListener, executeOn: DispatchQueue)

    /// Removes a previously registered listener. No-op if the listener is unknown.
    func removeListener(_ listener: ID5IdListener)

    /// Triggers a fetch regardless of the configured ``RefreshStrategy``. Bypasses the cache
    /// lookup and, under ``RefreshStrategy/scheduledAuto(_:)``, the ``RefreshGate``.
    /// Concurrent calls are deduplicated to a single network request.
    ///
    /// Typical triggers: user logged in / out, CMP banner dismissed, profile updated.
    func refreshNow()

    /// Full shutdown of the provider. After `stop()`:
    /// - ``recentId5Id`` returns `nil` (last delivered id and state are cleared)
    /// - existing listeners are dropped and no further callbacks fire
    /// - a late ``addListener(_:)`` does not replay any old state
    /// - subsequent `stop()` calls are no-ops.
    ///
    /// `stop()` does not clear the ``ID5SDK`` singleton; the stopped instance remains
    /// accessible until ``ID5SDK/reset()`` is called. To re-initialize with a different
    /// ``ProviderConfig``, call ``ID5SDK/reset()`` (which calls `stop()` internally) and
    /// then ``ID5SDK/initialize(config:)``.
    func stop()
}

/// Receiver of ID5 outcomes. Exactly one callback fires per delivery.
///
/// Held weakly by the provider. The host must retain a strong reference (a property, not a
/// local) for as long as it wants callbacks.
public protocol ID5IdListener: AnyObject {

    /// Called when the SDK has an ID5 ID to deliver, either from the cache or from a fresh
    /// network response. Inspect ``ID5Id/isFromCache`` to distinguish.
    func onId5IdReady(_ id5id: ID5Id)

    /// Called when the initial provisioning flow fails. Possible errors:
    /// ``ConsentTimeoutError``, ``ProvisioningTimeoutError``, or any underlying network /
    /// HTTP error from `URLSession`. A late successful fetch is still applied afterwards,
    /// so this callback may be followed by ``onId5IdReady(_:)``.
    func onError(_ error: Error)

    /// Called when the SDK has decided not to deliver an ID for a deterministic reason
    /// (consent denied, ATT-blocked, etc.). See ``NoIdReason``.
    func onNoId(_ reason: NoIdReason)
}

/// Immutable record carrying an ID5 ID and its associated metadata.
///
/// Delivered to ``ID5IdListener/onId5IdReady(_:)`` and exposed by ``ID5IdProvider/recentId5Id``.
public struct ID5Id: Sendable {

    /// The encrypted ID5 ID.
    public let userId: String

    /// Server-issued signature paired with ``userId``. The SDK sends it back on every refresh
    /// fetch for cache chaining. Opaque to the host.
    public let signature: String

    /// `true` when this delivery came from the on-device cache; `false` when it came from a
    /// fresh network response.
    public let isFromCache: Bool

    /// Date the server first issued this ID. `1970-01-01` (epoch zero) if the server omitted
    /// the timestamp.
    public let createdAt: Date

    /// Date the SDK received this response.
    public let fetchedAt: Date

    /// After this point the SDK considers this delivery expired. Used by refresh strategies.
    public let expiresAt: Date

    /// Per-EID payloads keyed by name (e.g. `"id5id"`, `"euid"`, `"gpid"`); the actual set
    /// depends on the partner's server-side configuration. Each value is the EID's JSON
    /// object encoded as UTF-8 bytes, compatible with the OpenRTB extended-identifier
    /// format. Parse with `JSONSerialization` or `JSONDecoder`. Pass-through; the SDK does
    /// not interpret the contents.
    public let eids: [String: Data]

    public init(
        userId: String,
        signature: String,
        isFromCache: Bool,
        createdAt: Date,
        fetchedAt: Date,
        expiresAt: Date,
        eids: [String: Data] = [:]
    ) {
        self.userId = userId
        self.signature = signature
        self.isFromCache = isFromCache
        self.createdAt = createdAt
        self.fetchedAt = fetchedAt
        self.expiresAt = expiresAt
        self.eids = eids
    }
}

/// Reason delivered to ``ID5IdListener/onNoId(_:)`` when the SDK decides not to provision an ID.
public enum NoIdReason: String, Codable, Sendable {

    /// The server returned a privacy-restricted response (e.g. CCPA opt-out, jurisdictional
    /// block) and there is no ID to deliver.
    case restricted

    /// Consent state explicitly denies provisioning (e.g. GDPR with Purpose 1 or vendor 131
    /// declined). The SDK does not attempt a fetch in this state.
    case noConsent

    /// The fetch was blocked by Apple's network privacy policy: ATT is not `authorized` and
    /// the SDK's Privacy Manifest declares the request domain as a tracking domain, so
    /// `URLSession` refused the request.
    case attBlocked

    /// Fallback used when the SDK cannot map the outcome to one of the above.
    case unknown
}

/// Holder of the global ``ID5IdProvider``. Read ``shared`` after ``ID5SDK/initialize(config:)``.
public enum ID5IdProviders {
    private static let logger = LoggerFactory.getLogger(category: "ID5SDK")
    private static let lock = NSLock()
    // swiftlint:disable:next force_unwrapping
    private static let defaultFetchEndpoint = URL(string: "https://api.id5-sync.com/gac/v1")!

    /// The global provider, set by ``ID5SDK/initialize(config:)`` and cleared by
    /// ``ID5SDK/reset()``. `nil` before the first initialise call.
    public internal(set) static var shared: (any ID5IdProvider)?

    @discardableResult
    internal static func initializeShared(_ config: ProviderConfig) -> any ID5IdProvider {
        lock.lock()
        defer { lock.unlock() }
        if let existing = ID5IdProviders.shared {
            logger.warn("initialize called twice, returning existing provider")
            return existing
        }
        logger.info("initializing SDK v\(ID5SDK.version) partnerId=\(config.partner.partnerId)")
        let endpoint = config.fetchEndpoint.flatMap(URL.init(string:)) ?? defaultFetchEndpoint
        let httpClient = DefaultHttpFetchClient(endpoint: endpoint)
        let uaProvider = DefaultUAProvider()
        let signalsProvider = SystemSignalsProvider(uaProvider: uaProvider)
        let fetcher = DefaultID5IdFetcher(
            httpClient: httpClient,
            config: config,
            signalsProvider: signalsProvider
        )
        let cache = UserDefaultsID5IdCache(userDefaults: .standard, partner: config.partner)
        let provider = DefaultID5IdProvider(
            config: config,
            fetcher: fetcher,
            cache: cache,
            attStatusProvider: config.attStatusProvider
        )
        provider.start()
        shared = provider
        return provider
    }

    internal static func resetShared() {
        lock.lock()
        defer { lock.unlock() }
        shared?.stop()
        shared = nil
    }
}

/// Delivered to ``ID5IdListener/onError(_:)`` when the SDK's wait for the Consent Provider
/// exceeds ``ProviderConfig/consentTimeoutMs``. The provider stays active and the listener
/// stays registered, but the SDK does not retry on its own; call ``ID5IdProvider/refreshNow()``
/// once consent is available to try again.
public struct ConsentTimeoutError: Error, CustomStringConvertible, Sendable {
    public let timeoutMs: Int
    public var description: String {
        "ConsentTimeoutError: ID5 consent not available within \(timeoutMs)ms"
    }
}

/// Delivered to ``ID5IdListener/onError(_:)`` when the provider's initial provisioning flow
/// (consent + ATT + fetch + first delivery) does not complete within
/// ``ProviderConfig/provisioningTimeoutMs``. A late successful fetch is still applied; the
/// listener may observe this error followed by ``ID5IdListener/onId5IdReady(_:)``.
public struct ProvisioningTimeoutError: Error, CustomStringConvertible, Sendable {
    public let timeoutMs: Int
    public var description: String {
        "ProvisioningTimeoutError: ID5 provisioning did not complete within \(timeoutMs)ms"
    }
}
