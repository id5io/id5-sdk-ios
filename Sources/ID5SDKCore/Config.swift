import Foundation

/// Identity of the partner integration and the user signals attached to it.
///
/// All signal fields are optional; populate what the host has at SDK initialisation time.
/// Signal changes after ``ID5SDK/initialize(config:)`` are not picked up by a second
/// `initialize` call (it is a no-op after the first). Use ``ID5SDK/reset()`` to swap signals
/// mid-process.
public struct PartnerConfig: Sendable {

    /// Positive integer assigned by ID5. Validated at init time.
    public let partnerId: Int

    /// Sent as `appid`. Defaults to `Bundle.main.bundleIdentifier`; override when the platform
    /// value is missing (e.g. unit-test targets) or differs from what ID5 should attribute
    /// the traffic to.
    public let applicationId: String?

    /// Sent as both `appVersion` and `ver`. Defaults to the `CFBundleShortVersionString` from
    /// `Bundle.main`; override when the host bundle does not expose it.
    public let applicationVersion: String?

    /// SHA-256 hex of a normalised email. Sent as `hem`. Build with
    /// ``HashedSignal/fromEmail(_:)`` or ``HashedSignal/init(hash:)``.
    public let hashedEmail: HashedSignal?

    /// SHA-256 hex of a normalised phone. Sent as `phone`. Build with
    /// ``HashedSignal/fromPhone(_:)`` or ``HashedSignal/init(hash:)``.
    public let hashedPhone: HashedSignal?

    /// Pass-through identifier supplied by the partner. Sent as `puid`. Verbatim, not hashed.
    public let partnerUserId: String?

    /// List of ID5 partners consented for all GDPR purposes, sent verbatim as `allowed_vendors`.
    /// Each entry is either the partner's IAB GVL ID (e.g. `"131"` for ID5 itself) or an ID5
    /// partner id of the form `"ID5-xxx"` (e.g. `"ID5-478"`; ask your ID5 representative before
    /// using this form). Only list vendors for which the host has obtained the necessary consent.
    public let allowedVendors: [String]?

    /// Builds a partner configuration.
    ///
    /// When `applicationId` / `applicationVersion` are not provided, the SDK falls back
    /// to `Bundle.main.bundleIdentifier` and the `CFBundleShortVersionString` from the
    /// host bundle's Info dictionary. Either can still resolve to `nil` if the host
    /// bundle does not declare them (mostly relevant in unit-test environments).
    ///
    /// - Parameter partnerId: Positive integer assigned by ID5.
    /// - Precondition: `partnerId > 0`.
    public init(
        partnerId: Int,
        applicationId: String? = nil,
        applicationVersion: String? = nil,
        hashedEmail: HashedSignal? = nil,
        hashedPhone: HashedSignal? = nil,
        partnerUserId: String? = nil,
        allowedVendors: [String]? = nil
    ) {
        precondition(partnerId > 0, "Partner ID must be greater than 0")
        self.partnerId = partnerId
        self.applicationId = applicationId ?? Bundle.main.bundleIdentifier
        self.applicationVersion = applicationVersion
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        self.hashedEmail = hashedEmail
        self.hashedPhone = hashedPhone
        self.partnerUserId = partnerUserId
        self.allowedVendors = allowedVendors
    }
}

/// Runtime policy and dependencies for the ``ID5IdProvider``.
///
/// `partner` is the only required field; everything else has a sensible default. Pass the
/// finished value to ``ID5SDK/initialize(config:)``.
public struct ProviderConfig: Sendable {

    let partner: PartnerConfig
    let refreshStrategy: RefreshStrategy
    let consentProvider: (any ConsentProvider)
    let consentTimeoutMs: Int
    let provisioningTimeoutMs: Int
    let attTimeoutMs: Int
    let uaTimeoutMs: Int
    let attStatusProvider: any ATTStatusProvider
    let fetchEndpoint: String?

    /// Builds a provider configuration.
    ///
    /// - Parameters:
    ///   - partner: Partner identity and signals.
    ///   - refreshStrategy: How the SDK keeps the ID fresh after the initial fetch. Default
    ///     ``RefreshStrategy/onStartOnly``.
    ///   - consentProvider: Source of IAB consent values. Default reads
    ///     `UserDefaults.standard` written by the host's CMP.
    ///   - consentTimeoutMs: Maximum wait for the Consent Provider before the listener
    ///     receives ``ConsentTimeoutError``. `0` waits forever.
    ///   - provisioningTimeoutMs: Maximum wall-clock time for the whole initial provisioning
    ///     flow (consent + ATT + fetch + first delivery). On timeout the listener receives
    ///     ``ProvisioningTimeoutError``; a late successful fetch is still applied afterwards.
    ///     `0` disables the watchdog. Must be `>= consentTimeoutMs`.
    ///   - attTimeoutMs: Maximum wait for ATT status to become final before the SDK proceeds
    ///     with whatever status is current. Does not raise an error. `0` waits forever.
    ///   - attStatusProvider: Source of the ATT status. Default reads
    ///     `ATTrackingManager.trackingAuthorizationStatus`.
    ///   - fetchEndpoint: Override the fetch endpoint. `nil` keeps the production endpoint.
    ///     Intended for testing / staging environments only.
    /// - Precondition: `consentTimeoutMs >= 0`, `attTimeoutMs >= 0`,
    ///   `provisioningTimeoutMs >= consentTimeoutMs`.
    public init(
        partner: PartnerConfig,
        refreshStrategy: RefreshStrategy = .onStartOnly,
        consentProvider: any ConsentProvider = ConsentProviders.cmp(),
        consentTimeoutMs: Int = 0,
        provisioningTimeoutMs: Int = 0,
        attTimeoutMs: Int = 0,
        uaTimeoutMs: Int = 200,
        attStatusProvider: any ATTStatusProvider = ATTStatusProviders.system(),
        fetchEndpoint: String? = nil
    ) {
        precondition(consentTimeoutMs >= 0, "Consent timeout must be greater than or equal to 0")
        precondition(
            provisioningTimeoutMs >= consentTimeoutMs,
            "provisioningTimeoutMs must be >= consentTimeoutMs"
        )
        precondition(attTimeoutMs >= 0, "attTimeoutMs must be greater than or equal to 0")
        precondition(uaTimeoutMs >= 0, "uaTimeoutMs must be greater than or equal to 0")
        self.partner = partner
        self.refreshStrategy = refreshStrategy
        self.consentProvider = consentProvider
        self.consentTimeoutMs = consentTimeoutMs
        self.provisioningTimeoutMs = provisioningTimeoutMs
        self.attTimeoutMs = attTimeoutMs
        self.uaTimeoutMs = uaTimeoutMs
        self.attStatusProvider = attStatusProvider
        self.fetchEndpoint = fetchEndpoint
    }
}
