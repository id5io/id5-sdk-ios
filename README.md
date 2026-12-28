# ID5 Mobile SDK for iOS

The ID5 Mobile SDK delivers the ID5 ID to iOS apps. The host initializes the SDK with a partner id, optionally provides user signals (hashed email, hashed phone, partner-supplied user id), and observes the identifier through a listener. Initialization is non-blocking, the SDK runs entirely on its own queues and exposes a single global provider for the rest of the app.

## Contents

- [Usage / Integration](#usage--integration)
  - [Requirements](#requirements)
  - [Install](#install)
  - [Quick start](#quick-start)
  - [Consent](#consent)
  - [Reading the ID](#reading-the-id)
  - [Prebid Mobile](#prebid-mobile)
  - [Signals](#signals)
  - [Recommended setup](#recommended-setup)
  - [Configuration reference](#configuration-reference)
  - [Refresh strategies](#refresh-strategies)
  - [Advanced](#advanced)
  - [Threading](#threading)
  - [Privacy](#privacy)
  - [Troubleshooting](#troubleshooting)
  - [Sample app](#sample-app)
- [License](#license)
- [Local development](#local-development)

## Usage / Integration

### Requirements

| | Value |
|---|---|
| Minimum iOS | 15.0 |
| Swift tools | 6.2 (Xcode 26+) |
| Required dependencies | none |
| Optional dependencies | Prebid Mobile 3.5.0+, with the `Prebid` package trait (see [Prebid Mobile](#prebid-mobile)) |
| Distribution | Swift Package Manager |

The SDK reads IDFA via the system `AdSupport` framework, no additional package required. IDFA delivery is gated by App Tracking Transparency; see [Consent](#consent) for the host's obligations around the ATT prompt and `NSUserTrackingUsageDescription`.

### Install

**Xcode UI:** *File → Add Package Dependencies*, paste `https://github.com/id5io/id5-sdk-ios.git`, choose a version, and add the `ID5SDKCore` library to the app target.

**`Package.swift`:**

```swift
dependencies: [
    .package(url: "https://github.com/id5io/id5-sdk-ios.git", from: "0.1.0"),
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "ID5SDKCore", package: "id5-sdk-ios"),
        ]
    ),
]
```

No additional build configuration is required. The package bundles its own `PrivacyInfo.xcprivacy`; see [Privacy](#privacy).

### Quick start

Initialize the SDK once you have everything you need to pass to it (`partnerId` and any user signals like `hashedEmail`, `hashedPhone`, `partnerUserId`). Initializing before signals are known means they will be missing from the first fetch; the SDK does not pick up signal changes from a second `initialize(config:)` call (it is a no-op after the first, see [Advanced](#advanced) for `reset()`).

Typical placement is `application(_:didFinishLaunchingWithOptions:)` on UIKit, or the `App`'s `init()` on SwiftUI, when all signals are known at app start; or right after the host has them (e.g. post-login).

**UIKit:**

```swift
import ID5SDKCore

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let partner = PartnerConfig(
            partnerId: <your-partner-id>,
            hashedEmail: HashedSignal.fromEmail("user@example.com")   // optional
        )
        let config = ProviderConfig(partner: partner)
        ID5SDK.initialize(config: config)
        return true
    }
}
```

**SwiftUI:**

```swift
import ID5SDKCore
import SwiftUI

@main
struct MyApp: App {
    init() {
        let partner = PartnerConfig(
            partnerId: <your-partner-id>,
            hashedEmail: HashedSignal.fromEmail("user@example.com")   // optional
        )
        let config = ProviderConfig(partner: partner)
        ID5SDK.initialize(config: config)
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
```

Attach a listener anywhere in the app. If an outcome has already been delivered, the listener replays it immediately:

```swift
class IdConsumer: ID5IdListener {
    func onId5IdReady(_ id5id: ID5Id) {
        // id5id.userId is the encrypted ID5 ID
    }
    func onNoId(_ reason: NoIdReason) {
        // .restricted, .noConsent, .attBlocked, or .unknown
    }
    func onError(_ error: Error) {
        // ConsentTimeoutError, ProvisioningTimeoutError, or network/HTTP error
    }
}

let consumer = IdConsumer()                  // retain strongly somewhere
ID5IdProviders.shared?.addListener(consumer)
```

> **The SDK holds listeners weakly.** Retain a strong reference (a property, not a local) for as long as you want callbacks, or the listener can be deallocated before it ever fires.

The SDK waits for the host CMP to publish a complete IAB consent snapshot before it fetches. Make sure a CMP is integrated and runs at app start; see [Consent](#consent) for details.

Callbacks run on the SDK's internal callback queue by default. To dispatch them elsewhere (e.g. the main queue), pass an `executeOn:` queue to `addListener(_:executeOn:)`; see [Advanced](#advanced) and [Threading](#threading).

### Consent

The SDK is consent-gated. It will not fetch until a complete IAB consent snapshot is available, and certain consent states block local caching. On iOS the SDK additionally observes the App Tracking Transparency status before each fetch.

#### CMP requirement

The SDK does not present any UI and does not call user-facing consent APIs. Integrate a Consent Management Platform (CMP) that writes the IAB TCF v2 / GPP keys to `UserDefaults.standard`, and initialise it **before** `ID5SDK.initialize(config:)`. If the CMP has not produced a complete snapshot by the time the SDK starts, the SDK waits.

#### Keys the SDK reads

The default Consent Provider reads from `UserDefaults.standard`:

| Key | Role |
|---|---|
| `IABTCF_gdprApplies` | GDPR applies flag (`1` / `0`) |
| `IABTCF_TCString` | TCF v2 consent string |
| `IABTCF_PurposeConsents` | Per-purpose consent bits |
| `IABTCF_VendorConsents` | Per-vendor consent bits (1-indexed, bit 131 = ID5) |
| `IABGPP_HDR_GppString` | GPP consent envelope |
| `IABGPP_GppSID` | GPP active section IDs (section `2` = TCFEU2) |
| `IABGPP_TCFEU2_PurposeConsents` | Per-purpose consent bits, GPP-nested fallback |
| `IABGPP_TCFEU2_VendorConsents` | Per-vendor consent bits, GPP-nested fallback |
| `IABUSPrivacy_String` | US Privacy (CCPA) string |

#### App Tracking Transparency

iOS conditions IDFA delivery on the host obtaining ATT authorization. The SDK reads `ATTrackingManager.trackingAuthorizationStatus` before each fetch; it does **not** present the ATT prompt. The host (or its CMP) is responsible for calling `ATTrackingManager.requestTrackingAuthorization(...)`, and should only do so after the user has granted the relevant consent in the CMP. Prompting users who declined the underlying purposes contradicts their stated choice and risks app-store policy issues.

How the SDK reacts to each status:

- **`notDetermined`**: the SDK waits until the status becomes final (`authorized`, `denied`, or `restricted`). Bounded by `attTimeoutMs` on `ProviderConfig`; default `0` waits forever. On timeout the SDK proceeds with `notDetermined`.
- **`authorized`**: IDFA is read and sent on the fetch (as `maid`, `maid_type = "IDFA"`).
- **`denied` / `restricted`**: IDFA is not sent, the fetch still proceeds. Apple's network privacy policy may block the request when ATT is not authorized and the SDK's Privacy Manifest lists the request domain as a tracking domain; in that case the listener receives `onNoId(.attBlocked)`. See [Troubleshooting](#troubleshooting).

#### Initialisation order

1. Application starts.
2. CMP initialises and shows its banner if needed under EU rules.
3. CMP writes the IAB keys above to `UserDefaults.standard`.
4. If the user granted the relevant consent in the CMP, the host prompts for ATT.
5. `ID5SDK.initialize(config: config)`.

Calling `initialize` before the CMP or ATT is settled is safe, the SDK simply waits. To bound the consent wait, set `consentTimeoutMs` on `ProviderConfig`; to bound the ATT wait, set `attTimeoutMs`. Default for both is `0`, wait forever. On consent timeout the listener receives `ConsentTimeoutError` through `onError`, like any other failure, and the SDK does not retry on its own until consent is available, call `refreshNow()` to try again. ATT timeout does not raise an error, the SDK proceeds with the current ATT status. See [Reading the ID](#reading-the-id) for what happens to the listener and the configured refresh strategy after an error.

#### Device access

Once consent is complete, the SDK reads two TCF signals to decide whether it may use the on-device cache:

- **Under GDPR** (`IABTCF_gdprApplies == 1`, or GPP section `2` active): Purpose 1 must be granted **and** vendor 131 (ID5) must be granted. Otherwise the cache is cleared and the SDK proceeds without it (fetch still fires).
- **Outside GDPR:** device access is always allowed; Purpose 1 and vendor consent are not consulted.

CCPA opt-out does not block device access; it is enforced server-side by the fetch.

#### Custom providers

If the host app sources consent from somewhere other than `UserDefaults.standard` (a non-IAB CMP, a wrapping library, etc.), pass a custom `ConsentProvider` to `ProviderConfig`. The same applies for ATT: pass a custom `ATTStatusProvider` if the host already tracks the ATT lifecycle and prefers to feed it to the SDK explicitly. See [Advanced](#advanced).

#### `Consent` shape

Each IAB field on `Consent` is a typed wrapper conforming to `ConsentSignal` rather than a raw `String?`:

| Field | Wrapper |
|---|---|
| `tcfConsentString` | `TcfConsentString` |
| `purposeConsents` | `PurposeConsents` — exposes `granted(_ purposeId: Int) -> Bool?` |
| `vendorConsents` | `VendorConsents` — exposes `granted(_ vendorId: Int) -> Bool?` |
| `usPrivacyString` | `UsPrivacyString` |
| `gppString` | `GppString` |
| `gppSid` | `GppSid` — exposes `contains(_ section: Int) -> Bool` |

Each wrapper carries the raw value in its `.raw: String?` accessor. Use the per-type `.none` sentinel (e.g. `TcfConsentString.none`) for "CMP did not write the key"; `.none.raw` returns `nil`. `gdprApplies` stays a nullable `Bool` — `true` / `false` / `nil` are three distinct states in the IAB spec.

For convenience, `Consent.ofRaw(...)` takes raw `String?` values and wraps each in its typed signal:

```swift
let consent = Consent.ofRaw(
    gdprApplies: true,
    tcfConsentString: "CO-...",
    purposeConsents: "11111111",
    vendorConsents: String(repeating: "0", count: 130) + "1",
    usPrivacyString: "1YNN",
    gppString: nil,
    gppSid: nil
)
```

### Reading the ID

Two ways to consume the ID:

**1. Listener (recommended).** Notified on every delivery, including the replay of the most recent outcome when the listener is added.

```swift
class IdConsumer: ID5IdListener {
    func onId5IdReady(_ id5id: ID5Id) {
        let userId = id5id.userId            // encrypted ID5 ID
        let fresh = !id5id.isFromCache       // true on a network delivery
        // ...
    }
    func onNoId(_ reason: NoIdReason) { /* ... */ }
    func onError(_ error: Error) { /* ... */ }
}

let consumer = IdConsumer()                  // retain strongly, see Quick start
ID5IdProviders.shared?.addListener(consumer)
```

**2. One-shot read.** Returns the most recently delivered ID, or `nil` if none has been delivered yet (consent still pending, fetch still in flight, or the SDK has been stopped).

```swift
if let id = ID5IdProviders.shared?.recentId5Id {
    let userId = id.userId
}
```

> Prefer the listener. `recentId5Id` is a snapshot that may not yet exist at the moment of the call; a listener guarantees a callback as soon as the SDK has something to deliver.

#### Errors and listener lifecycle

`onError` carries any failure the SDK could not recover from: `ConsentTimeoutError`, `ProvisioningTimeoutError`, or a network / HTTP error from `URLSession`. None of them unregister the listener, it stays attached until the host calls `removeListener(_:)` or `stop()`. A late successful fetch can still reach the same listener afterwards (e.g. after a `ProvisioningTimeoutError`, where the underlying fetch keeps running and a later success delivers `onId5IdReady`).

The listener is the host's hook for reacting to any outcome; the SDK does not impose a policy of its own. Handle an error however the app needs from inside the callback: call `stop()` or `removeListener(_:)` to tear down, `refreshNow()` to retry, or nothing at all to wait for the next delivery.

An error never changes the configured refresh strategy, and does not by itself schedule a retry: under `scheduledAuto` the timer is re-armed only after a successful fetch, so a failed refresh pauses auto-refresh until the gate next transitions to allowed or you call `refreshNow()`. Under `onIdAccess` the next stale read re-triggers a refresh (rate-limited to one per 30s).

#### What `ID5Id` carries

`ID5Id` is an immutable `struct`:

| Field | Type | Meaning |
|---|---|---|
| `userId` | `String` | The encrypted ID5 ID. |
| `signature` | `String` | ID5 SDK internal value. Server-issued signature paired with `userId`; the SDK sends it back on every refresh fetch for cache chaining. Treated as opaque by the host. |
| `isFromCache` | `Bool` | `true` when this delivery came from the on-device cache, `false` when it came from a fresh network response. |
| `createdAt` | `Date` | When the server first issued this ID. `1970-01-01` if the server omitted the timestamp. |
| `fetchedAt` | `Date` | When the SDK received this response. |
| `expiresAt` | `Date` | After this point the SDK considers this delivery expired. Used by refresh strategies. |
| `eids` | `[String: Data]` | Per-EID payloads keyed by name (e.g. `"id5id"`, `"euid"`, `"gpid"`); the actual set depends on the partner's server-side configuration. Each value is the EID's JSON object encoded as UTF-8 bytes, compatible with the [OpenRTB extended-identifier format](https://github.com/InteractiveAdvertisingBureau/openrtb2.x/blob/main/2.6.md#3227---object-eid-); parse with `JSONSerialization` or `JSONDecoder`. Pass-through, the SDK does not interpret the contents. |

### Prebid Mobile

The `ID5SDKPrebidAdapter` library adds the EIDs of the ID5 ID to [Prebid Mobile](https://github.com/prebid/prebid-mobile-ios) bid requests. It requires Prebid Mobile 3.5.0 or later and is built when the `Prebid` package trait is enabled; with the trait disabled, Prebid Mobile is not part of the app's dependency graph.

**`Package.swift`:**

```swift
dependencies: [
    .package(
        url: "https://github.com/id5io/id5-sdk-ios.git",
        from: "0.2.0",
        traits: ["Prebid"]
    ),
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "ID5SDKCore", package: "id5-sdk-ios"),
            .product(name: "ID5SDKPrebidAdapter", package: "id5-sdk-ios"),
        ]
    ),
]
```

**Xcode project (Xcode 26.4 or later):** add the `ID5SDKPrebidAdapter` library to the app target and enable the `Prebid` trait of the package in the project's *Package Dependencies* view.

Register the provider returned by `ID5SDK.initialize(config:)`:

```swift
import ID5SDKCore
import ID5SDKPrebidAdapter

let id5 = ID5SDK.initialize(config: providerConfig)
ID5Prebid.register(id5)
```

The adapter registers an `ExtendedIdProvider` plugin (`Prebid.register(_:as:)` with `.extendedIds`). Prebid Mobile reads the current ID5 EIDs on every bid request:

- Each bid request reads `recentId5Id`; under `.onIdAccess` a stale read triggers a refresh.
- Prebid Mobile sends one EID per `source`. An ID set through `Targeting` with the same source as an ID5 EID is sent in its place.
- `ID5Prebid.unregister()` stops the integration.
- A provider replaced through `ID5SDK.reset()` and `ID5SDK.initialize(config:)` has to be registered again.

#### Prebid Mobile below 3.5.0

Use `ID5SDKCore` alone, with the `Prebid` trait disabled, and write the EIDs into the external user IDs of `Targeting` from a listener:

```swift
import ID5SDKCore
import PrebidMobile

final class ID5PrebidBridge: ID5IdListener {
    func onId5IdReady(_ id5id: ID5Id) {
        Targeting.shared.setExternalUserIds(id5id.eids.values.compactMap(Self.externalUserId))
    }

    func onNoId(_ reason: NoIdReason) {
        Targeting.shared.setExternalUserIds([])
    }

    func onError(_ error: Error) {}

    private static func externalUserId(_ data: Data) -> ExternalUserId? {
        guard
            let eid = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let source = eid["source"] as? String,
            let uids = eid["uids"] as? [[String: Any]]
        else { return nil }
        let uniqueIds = uids.compactMap { uid -> UserUniqueID? in
            guard
                let id = uid["id"] as? String,
                let atype = uid["atype"] as? NSNumber
            else { return nil }
            return UserUniqueID(uniqueId: id, aType: atype, ext: uid["ext"] as? [String: Any])
        }
        guard !uniqueIds.isEmpty else { return nil }
        return ExternalUserId(source: source, uids: uniqueIds, ext: eid["ext"] as? [String: Any])
    }
}

let bridge = ID5PrebidBridge() // keep a strong reference
id5.addListener(bridge, executeOn: .main)
```

- `Targeting` does not synchronize access to the external user IDs in these versions: keep the listener on the main queue and request bids from the main thread.
- `setExternalUserIds(_:)` replaces the whole list, the IDs of other sources included.
- The EIDs change on an ID5 ID delivery, not on a bid request.
- A uid without `atype` is skipped, because `UserUniqueID` requires one; an EID left without uids is not sent.
- Before Prebid Mobile 3.3.1 the initializer is `UserUniqueID(id:aType:ext:)`.

### Signals

The SDK sends a set of signals on each fetch. Some are collected automatically from the platform; others are supplied by the integrator on the `PartnerConfig`.

#### Integrator-supplied signals

All optional. Set what the host has at initialization time.

| Field | Sent as | Notes |
|---|---|---|
| `hashedEmail` | `hem` | SHA-256 hex of a normalised email. Build with `HashedSignal.fromEmail("user@example.com")` (raw, normalisation handled by the SDK) or `HashedSignal(hash: "<64-hex>")` (already hashed). |
| `hashedPhone` | `phone` | SHA-256 hex of a normalised phone (digits only, leading `+` preserved). Build with `HashedSignal.fromPhone("+44 20 7946 0958")` or `HashedSignal(hash: "<64-hex>")`. |
| `partnerUserId` | `puid` | Pass-through identifier supplied by the partner. Verbatim, not hashed. |
| `allowedVendors` | `allowed_vendors` | `[String]` of ID5 partners consented for all GDPR purposes, passed verbatim. Each entry is either the partner's IAB GVL ID (e.g. `"131"` for ID5 itself) or an ID5 partner id of the form `"ID5-xxx"` (e.g. `"ID5-478"`; ask your ID5 representative before using this form). Only list vendors for which the host has obtained the necessary consent. |

Email and phone normalisation matches the ID5 server-side expectation:

- **Email**: trimmed, lowercased, then for Gmail / Googlemail addresses the local part has `+...` suffixes stripped and dots removed.
- **Phone**: trimmed, all non-digit characters removed, a leading `+` is preserved if present.
- **Pre-hashed hex** (`HashedSignal(hash:)`): lower-cased so the value is canonical and matches the output of `fromEmail`/`fromPhone` for the same bytes.

`fromEmail(_:)` / `fromPhone(_:)` return `nil` if the input is unusable (syntactically invalid email, or a phone that contains any letter or has fewer than 5 digits after normalisation). `HashedSignal(hash:)` returns `nil` if the string is not a 64-character hex.

```swift
let email = HashedSignal.fromEmail(rawEmail)

let partner = PartnerConfig(
    partnerId: <your-partner-id>,
    hashedEmail: email,                          // may be nil, that's fine
    partnerUserId: "crm-12345",
    allowedVendors: ["33", "131"]
)
```

#### Automatically collected signals

| Sent as | Source |
|---|---|
| `appid` | `Bundle.main.bundleIdentifier` by default; override via `PartnerConfig.applicationId`. |
| `appVersion`, `ver` | `CFBundleShortVersionString` from `Bundle.main` by default; override via `PartnerConfig.applicationVersion`. Both can resolve to `nil` in unit-test bundles. |
| `ua` | One-shot `WKWebView.evaluateJavaScript("navigator.userAgent")` at SDK initialization; a conservative iPhone Safari fallback is used until the result arrives (typically <100 ms). |
| `accept_language` | Browser-style Accept-Language header built from `Locale.preferredLanguages` (first tag without `q`, subsequent tags decrement `q` from 0.9 by 0.1). |
| `maid`, `maid_type` | IDFA via `ASIdentifierManager`. Omitted when ATT is not `authorized` or the system returns the zero UUID. `maid_type = "IDFA"`. |
| `idfv` | `UIDevice.current.identifierForVendor` (per-vendor identifier scoped to the host bundle). |
| `att` | ATT status as integer: `0` when `authorized`, `1` when `denied` or `restricted`; omitted when `notDetermined`. |
| `origin`, `originVersion` | Hardcoded: `"ios-sdk"` and `ID5SDK.version`. |

Set `applicationVersion` explicitly when the host bundle does not reliably declare `CFBundleShortVersionString` (e.g. unit-test targets).

### Recommended setup

A short checklist to get the strongest signal coverage and avoid silent omissions in the fetch:

- **Integrate a CMP** that writes the IAB TCF v2 / GPP keys to `UserDefaults.standard` and runs before `ID5SDK.initialize(config:)`. See [Consent](#consent).
- **Prompt for ATT** after the user has granted the relevant consent in the CMP. Without an ATT decision the SDK waits up to `attTimeoutMs` (default `0`, wait forever) before proceeding without IDFA. See [Consent](#consent).
- **Pass `hashedEmail` and/or `hashedPhone`** when the host has them. Prefer `HashedSignal.fromEmail(raw)` / `HashedSignal.fromPhone(raw)` so the SDK applies the canonical normalisation before hashing. Use `HashedSignal(hash: hex)` only when the value already arrives pre-hashed from another source. See [Passing partner data to ID5](https://wiki.id5.io/docs/passing-partner-data-to-id5) for the normalisation rules.
- **Set `applicationVersion`** on the `PartnerConfig` when the host bundle does not reliably expose `CFBundleShortVersionString` (most commonly unit-test targets). Same applies to `applicationId` if `Bundle.main.bundleIdentifier` is missing.
- **Initialize late enough** that the signals the host wants to send are already known. `ID5SDK.initialize(config:)` is one-shot per process; signal changes after the first call require `ID5SDK.reset()` (see [Advanced](#advanced)).

### Configuration reference

#### `PartnerConfig`

| Field | Default | Required | Notes |
|---|---|---|---|
| `partnerId` | | yes | Positive integer assigned by ID5. Validated at `init`. |
| `applicationId` | `Bundle.main.bundleIdentifier` | no | Sent as `appid`. Override when the platform value is missing (e.g. unit-test targets) or differs from what ID5 should attribute the traffic to. |
| `applicationVersion` | `CFBundleShortVersionString` from `Bundle.main` | no | Sent as both `appVersion` and `ver`. Override when the host bundle does not expose it. |
| `hashedEmail` | | no | `HashedSignal`. Sent as `hem`. See [Signals](#signals). |
| `hashedPhone` | | no | `HashedSignal`. Sent as `phone`. See [Signals](#signals). |
| `partnerUserId` | | no | Pass-through identifier. Sent as `puid`. |
| `allowedVendors` | | no | `[String]` of ID5 partners consented for all GDPR purposes. Sent verbatim as `allowed_vendors`. See [Signals](#signals). |

#### `ProviderConfig`

| Field | Default | Required | Notes |
|---|---|---|---|
| `partner` | | yes | The `PartnerConfig`. |
| `refreshStrategy` | `.onStartOnly` | no | See [Refresh strategies](#refresh-strategies). |
| `consentProvider` | `ConsentProviders.cmp()` (reads `UserDefaults.standard`) | no | See [Consent](#consent) and [Advanced](#advanced). |
| `consentTimeoutMs` | `0` (wait forever) | no | Maximum wait for the Consent Provider before the listener receives `ConsentTimeoutError`. |
| `provisioningTimeoutMs` | `0` (disabled) | no | Maximum wall-clock time for the whole initial provisioning flow (consent + ATT + fetch + first delivery). On timeout the listener receives `ProvisioningTimeoutError`; a late successful fetch is still applied (listeners may observe `onError` followed by `onId5IdReady`). Must be `>= consentTimeoutMs`. |
| `attTimeoutMs` | `0` (wait forever) | no | Maximum wait for ATT status to become final before the SDK proceeds with whatever status is current. Does not raise an error. See [Consent](#consent). |
| `uaTimeoutMs` | `200` | no | Maximum wait for the device User-Agent, which resolves asynchronously via `WKWebView`, before the first fetch proceeds with a fallback User-Agent. `0` proceeds immediately with the fallback. |
| `attStatusProvider` | `ATTStatusProviders.system()` (reads `ATTrackingManager.trackingAuthorizationStatus`) | no | See [Consent](#consent) and [Advanced](#advanced). |
| `fetchEndpoint` | `https://api.id5-sync.com/gac/v1` | no | Override is intended for testing / staging environments only. |

Both configurations are immutable Swift structs with public initializers; named arguments and defaults make the rest optional. `partner` is the only required field on `ProviderConfig`; everything else has a sensible default.

### Refresh strategies

All three strategies fetch once on `initialize` (subject to consent and cache rules); they differ in what happens **after** the first delivery. Pick the one that matches the host's runtime.

| Use case | Strategy |
|---|---|
| App that just reads the ID once near start, refreshes only on host-triggered events (login, profile change). | `.onStartOnly` (default) |
| Long-running app that needs the ID to stay fresh in the background while it is active. | `.scheduledAuto(gate)` |
| App that reads the ID rarely and prefers refresh on read instead of a timer. | `.onIdAccess` |

#### `.onStartOnly` (default)

Fetch once on start, then idle. `refreshNow()` (see [Advanced](#advanced)) is the only way to refresh after that. Suitable for short-lived sessions or for apps that explicitly drive refreshes from lifecycle events of their own.

#### `.scheduledAuto(gate)`

Fetch once on start, then schedule the next refresh at the response's `expiresAt`. Each refresh response resets the timer to its own `expiresAt`.

Scheduled refreshes should align with the host app's runtime expectations. The SDK does not assume what "an appropriate moment" means for the integrator's product; the integrator supplies a `RefreshGate` that reports when a scheduled refresh is currently allowed to fire.

```swift
let config = ProviderConfig(
    partner: partner,
    refreshStrategy: .scheduledAuto(ForegroundGate())
)
```

A scheduled refresh fires only when both conditions hold: the previous response has reached its `expiresAt` **and** the gate currently reports allowed. When the gate flips to blocked, any pending scheduled refresh is cancelled until it allows again.

The typical implementation bridges the app's foreground / background lifecycle (e.g. observing `UIScene.willEnterForegroundNotification` and `didEnterBackgroundNotification`). For continuously-active devices (kiosks, in-vehicle dashboards, headless services) use the built-in `RefreshGates.unrestricted()`:

```swift
.scheduledAuto(RefreshGates.unrestricted())
```

`refreshNow()` always bypasses the gate.

#### `.onIdAccess`

Fetch once on start, then idle until the host reads the provider past the response's `expiresAt`. That read returns the cached value immediately **and** triggers an asynchronous refresh in the background; the next read sees the refreshed value. Self-throttled to at most one refresh per 30 seconds.

Suitable for apps that read the ID rarely and would prefer not to maintain a timer at all.

#### `RefreshGate` contract

`RefreshGate` is a protocol the integrator implements for `scheduledAuto`:

```swift
public protocol RefreshGate: Sendable {
    func register(_ listener: any RefreshGateListener)
    func release()
}

public protocol RefreshGateListener: AnyObject, Sendable {
    func onRefreshAllowed()
    func onRefreshBlocked()
}
```

- `register(_:)` is called once by the SDK. The implementation **must** call the listener synchronously inside `register(_:)` to report the initial state, then call it asynchronously on every transition.
- `release()` is called once from `ID5IdProvider.stop()`. The implementation should detach any observers it registered.
- Listener callbacks may come from any thread; the SDK serialises them internally.

### Advanced

#### Listener callback queue

By default, listener callbacks run on the SDK's internal serial DispatchQueue `io.id5.sdk.provider.callback` (see [Threading](#threading)). To dispatch them somewhere else, pass an `executeOn:` argument. The host app is the only place that knows which queue is appropriate for its architecture (main queue, a worker queue, a custom serial queue, etc.). For example, dispatching to the main queue looks like this:

```swift
ID5IdProviders.shared?.addListener(consumer, executeOn: .main)
```

#### Forcing a refresh

`refreshNow()` triggers a fetch regardless of strategy. It bypasses the cache lookup and (under `scheduledAuto`) the `RefreshGate`. Concurrent calls are deduplicated to a single network request.

```swift
ID5IdProviders.shared?.refreshNow()
```

Typical triggers: user logged in / out, CMP banner dismissed, profile updated.

#### Custom `ConsentProvider`

Use a custom provider when the host sources consent from somewhere other than `UserDefaults.standard` (a non-IAB CMP, a wrapping library, a server-pushed value, tests).

```swift
public protocol ConsentProvider: Sendable {
    func getConsent() -> Consent?
}
```

The provider must be safe to call from any thread and must return quickly (the SDK calls it from its hot path). Two built-in factories are available:

```swift
ConsentProviders.cmp()                       // default; reads UserDefaults.standard
ConsentProviders.constant(staticConsent)     // returns a fixed Consent on every call
```

`Consent` carries the same fields the SDK reads from `UserDefaults`: `gdprApplies`, `tcfConsentString`, `purposeConsents`, `vendorConsents`, `usPrivacyString`, `gppString`, `gppSid`.

#### Custom `ATTStatusProvider`

Use a custom provider when the host already tracks the ATT lifecycle and prefers to feed it to the SDK explicitly (or in tests where `ATTrackingManager` is unavailable).

```swift
public protocol ATTStatusProvider: Sendable {
    func currentStatus() -> ATTStatus
}
```

Two built-in factories:

```swift
ATTStatusProviders.system()                  // default; reads ATTrackingManager.trackingAuthorizationStatus
ATTStatusProviders.constant(.authorized)     // fixed status on every call
```

`ATTStatus` cases: `.notDetermined`, `.authorized`, `.denied`, `.restricted`.

#### Custom `RefreshGate`

Implement `RefreshGate` to bridge `scheduledAuto` to the host's notion of "currently active". Sketch using `UIScene` foreground/background notifications:

```swift
final class ForegroundGate: RefreshGate {
    private weak var listener: (any RefreshGateListener)?
    private var observers: [NSObjectProtocol] = []

    func register(_ listener: any RefreshGateListener) {
        self.listener = listener
        listener.onRefreshAllowed()  // assume foreground at SDK init time

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(
            forName: UIScene.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.listener?.onRefreshAllowed() })
        observers.append(nc.addObserver(
            forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.listener?.onRefreshBlocked() })
    }

    func release() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }
}
```

See [Refresh strategies](#refresh-strategies) for the contract.

#### Stopping and resetting

`ID5IdProvider.stop()` shuts down the current provider: cancels scheduled work, releases resources, drops listeners, clears in-memory state. The singleton reference held by `ID5SDK` is **not** cleared; a subsequent `ID5SDK.initialize(config:)` returns the stopped instance with a warning and the new config is ignored.

`ID5SDK.reset()` calls `stop()` on the current provider and clears the singleton reference, so the next `ID5SDK.initialize(config:)` creates a fresh provider. Use this to swap configuration mid-process (e.g. picking up new signals after login).

```swift
ID5SDK.reset()
ID5SDK.initialize(config: newConfig)
```

Production apps typically initialize once per process and rely on process death to release resources; `reset()` is mainly useful in tests and in narrow configuration-change scenarios.

#### Trace mode

`ID5SDK.traceEnabled = true` adds `_trace=true` to every outgoing fetch payload, which makes the server return a verbose response useful for ID5 support when diagnosing a specific issue. Toggleable at runtime from any thread; off by default. Leave off in production; enable only when ID5 support asks for it.

### Threading

The SDK runs entirely off the caller's thread. `ID5SDK.initialize(config:)` returns immediately; consent polling, ATT polling, the fetch, cache I/O and timer scheduling all happen on the SDK's own queues. No host thread is blocked by the SDK at any point. The goal is to run in the background out of the host app's way and deliver the best ID5 ID it can, as soon as it can.

#### Queues the SDK uses

| Name | Kind | Lifetime | Purpose |
|---|---|---|---|
| `io.id5.sdk.provider.work` | Serial `DispatchQueue` | Same as the provider | State mutations, consent polling, ATT polling, cache lookup, fetch dispatch, response handling, refresh scheduling. |
| `io.id5.sdk.provider.callback` | Serial `DispatchQueue` | Same as the provider | Default queue for listener callbacks; overridden per listener via `addListener(_:executeOn:)`. |
| `URLSession.shared` worker | System-managed | System | HTTP fetch I/O. Shared with the host app, the SDK does not own it. |
| Main thread, one-shot | System | Transient at init | `WKWebView.evaluateJavaScript("navigator.userAgent")` for UA derivation; the `WKWebView` is released as soon as the callback fires. |

#### Where listener callbacks run

By default, listener callbacks are dispatched to `io.id5.sdk.provider.callback`, a serial DispatchQueue owned by the SDK. The SDK does not impose a queue choice on the host because the host knows which queue suits its architecture (main queue, a custom worker queue, etc.). Pass an `executeOn:` queue on `addListener(_:executeOn:)` to dispatch elsewhere; see [Advanced](#advanced).

#### Implications for the host

- The SDK never calls into UIKit / SwiftUI lifecycle objects by itself; it cannot leak a view controller or scene reference.
- Listener implementations should not block the callback queue. If a callback needs to do heavy work (database writes, network calls, large JSON parses), either pass `executeOn:` for that listener or dispatch the work off the queue manually.
- The queue labels above appear verbatim in Instruments, crash reports and stack traces, useful when triaging issues that touch the SDK.

### Privacy

#### What the SDK collects

The SDK sends a request to `https://api.id5-sync.com/gac/v1` on initialization and on every refresh. The full request payload is described in [Signals](#signals); the privacy-relevant entries are:

| Sent as | Source | When omitted |
|---|---|---|
| `hem` | `PartnerConfig.hashedEmail` (hashed by the SDK or supplied pre-hashed by the host) | When the host does not provide it. |
| `phone` | `PartnerConfig.hashedPhone` (same) | When the host does not provide it. |
| `puid` | `PartnerConfig.partnerUserId` (verbatim) | When the host does not provide it. |
| `maid`, `maid_type` | IDFA via `ASIdentifierManager` | When ATT is not `authorized` or the system returns the zero UUID. |
| `idfv` | `UIDevice.current.identifierForVendor` | When the system returns `nil` (unusual environments). |
| `att` | `ATTrackingManager.trackingAuthorizationStatus` | When status is `notDetermined`. |
| `gdpr`, `gdpr_consent`, `us_privacy`, `gpp_sid`, `gpp_string` | Default Consent Provider (IAB keys in `UserDefaults.standard`) | When the host CMP did not write them. |
| `appid`, `appVersion`, `ver`, `ua`, `accept_language` | Platform (bundle id, app version, WebView UA, current locale) | Not omitted under normal conditions. |

The table above lists everything the SDK collects from the device or the host that could be considered personal or identifying.

The fetch payload also carries a small set of **internal protocol fields**, used purely for SDK housekeeping (request identification, version tagging, cache continuity, debug switches). They are not derived from the device or the user, they do not identify a person, and they exist solely to make the request / response cycle work:

| Field | Role |
|---|---|
| `partner` | The partner id from `PartnerConfig`. |
| `origin`, `originVersion` | Hardcoded SDK identifier and version. |
| `signature` | Server-issued signature returned with the previous response, sent back so the server can chain fetches. Opaque to the host (see [Reading the ID](#reading-the-id)). |
| `nb` | Counter of how many times the cached ID has been delivered to listeners since the last fetch wrote it. |
| `_trace` | Boolean, sent only when [trace mode](#advanced) is on. |

The SDK does not read or transmit anything beyond the fields documented in [Signals](#signals), [Consent](#consent), and this internal-protocol table.

#### Local storage

The SDK persists its cache in `UserDefaults.standard`:

| | Value |
|---|---|
| Backing store | `UserDefaults.standard` |
| Scope | Per-partner namespace; every key is suffixed `_{partnerId}` |

Keys written:

| Key | Type | Purpose |
|---|---|---|
| `response_json_{partnerId}` | `String` | Raw server response, served on cache hits. |
| `cache_timestamp_{partnerId}` | `Int` (epoch-ms) | Timestamp of last save, used for expiry / staleness. |
| `consent_hash_{partnerId}` | `String` (SHA-256 hex) | Digest of the consent snapshot at save time, used to detect consent changes. |
| `provisioned_count_{partnerId}` | `Int` | Number of times the cached ID has been delivered since the last fetch wrote it. |
| `no_id_reason_{partnerId}` | `String` | Cached "no id" reason, mutually exclusive with `response_json`. |

The cache is cleared automatically when consent revokes device access (see [Consent](#consent)), when an entry is older than 90 days, or when the stored payload cannot be parsed.

#### Privacy Manifest

The SDK ships a `PrivacyInfo.xcprivacy` declaring its data practices to App Store Connect:

| Key | Value |
|---|---|
| `NSPrivacyTracking` | `true` |
| `NSPrivacyTrackingDomains` | `["id5-sync.com"]` |

Collected data types, all marked **linked to user** and **used for tracking** under purpose **third-party advertising**:

| Type | Identifier |
|---|---|
| Email Address | `NSPrivacyCollectedDataTypeEmailAddress` |
| Phone Number | `NSPrivacyCollectedDataTypePhoneNumber` |
| User ID | `NSPrivacyCollectedDataTypeUserID` |
| Device ID | `NSPrivacyCollectedDataTypeDeviceID` |

Required Reason APIs:

| Category | Reason |
|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` |

The host app publishes its own `PrivacyInfo.xcprivacy`. Apple aggregates the SDK's manifest with the host's at app validation time; declarations in both must be consistent with what the app actually does.

#### App Store privacy labels

When publishing an app that integrates the SDK, declare the data the SDK contributes on the publisher's behalf in App Store Connect. The exact wording depends on the host app's overall data collection, but the SDK alone contributes:

| Data type | Collected when | Linked to user | Used for tracking | Purpose |
|---|---|---|---|---|
| Email Address | Host passes `hashedEmail` on `PartnerConfig` | Yes | Yes | Third-party advertising |
| Phone Number | Host passes `hashedPhone` on `PartnerConfig` | Yes | Yes | Third-party advertising |
| User ID | Host passes `partnerUserId`; the ID5 ID is issued by the server | Yes | Yes | Third-party advertising |
| Device ID | IDFA when ATT is `authorized`; IDFV unconditionally | Yes | Yes | Third-party advertising |

### Troubleshooting

#### Listener never fires

The SDK waits for a complete IAB consent snapshot before fetching. If the listener never receives anything:

- Verify the CMP is initialised **before** `ID5SDK.initialize(config:)` and is actually writing IAB keys to `UserDefaults.standard`. A quick check from a debug build:
  ```swift
  let defaults = UserDefaults.standard
  print("ID5: TCString =", defaults.string(forKey: "IABTCF_TCString") ?? "nil")
  print("ID5: GPP =", defaults.string(forKey: "IABGPP_HDR_GppString") ?? "nil")
  ```
- Under GDPR, the keys appear only after the user interacts with the CMP banner. Without interaction the SDK waits forever (`consentTimeoutMs == 0`). Set a non-zero `consentTimeoutMs` if a deterministic outcome is needed; on timeout the listener receives `ConsentTimeoutError`.
- Check that a strong reference to the listener is retained. The SDK holds listeners weakly; a listener created as a local can be deallocated before it fires.

#### `recentId5Id` returns `nil`

`nil` means the SDK has not delivered an outcome yet (consent still pending, ATT still pending, fetch in flight, or `stop()` has been called). It is not an error state. Use a listener; the SDK will call back as soon as it has something. If an outcome has already been delivered, `addListener(_:)` replays it immediately.

#### `onNoId(.attBlocked)`

The fetch was blocked by Apple's network privacy policy: ATT is not `authorized` and the SDK's Privacy Manifest declares `id5-sync.com` as a tracking domain, so `URLSession` refuses the request. Apple surfaces this as a generic "The Internet connection appears to be offline" error; the SDK detects the tracker-blocked signal and maps the outcome to `.attBlocked`. Either prompt for ATT (after the user has granted the relevant consent in the CMP, see [Consent](#consent)), or accept this outcome.

#### SDK logs

The SDK writes to the Apple unified logging system (`os_log`) under subsystem `ID5SDK`. Severity maps to standard `OSLogType` values.

**Filter SDK output in Console.app:**

Set the search field to `subsystem:ID5SDK`.

**Filter via the `log` CLI:**

```bash
log stream --predicate 'subsystem == "ID5SDK"' --level debug
```

By default, debug and info messages are not persisted on device; pass `--level debug` (CLI) or enable "Include Debug Messages" in Console.app to see them.

Each line is tagged with the originating category, mostly named after the class that wrote it (`ID5SDK`, `HashedSignal`, `UserDefaultsID5IdCache`, etc.). Filter further by category: `subsystem == "ID5SDK" AND category == "ID5SDK"`.

#### IDFA is always missing on the fetch

`maid` and `maid_type` are omitted when:

- ATT status is not `authorized` (see [Consent](#consent)).
- `ASIdentifierManager` returns the zero UUID (`00000000-0000-0000-0000-000000000000`), which the system uses when the host cannot read IDFA.

Both conditions are host-side or device state, not something the SDK can change.

#### `ProvisioningTimeoutError`

The whole initial flow (consent + ATT + fetch + first delivery) did not complete within `provisioningTimeoutMs`. Typical causes:

- `provisioningTimeoutMs` is too tight for the CMP's wait time plus a round-trip on a slow network. The fetch itself can take seconds on a cold network connection; combined with a CMP banner that the user has to dismiss, a sub-2-second budget is unrealistic.
- The CMP is not writing IAB keys at all (also triggers `ConsentTimeoutError` first if `consentTimeoutMs < provisioningTimeoutMs`).
- ATT is `notDetermined` and `attTimeoutMs` is high relative to `provisioningTimeoutMs`.

A late successful fetch is still applied after the timeout, so a listener may observe `onError` followed by a later `onId5IdReady`.

#### Surfacing SDK queues in Instruments and crash reports

SDK queue labels are `io.id5.sdk.provider.work` and `io.id5.sdk.provider.callback` (see [Threading](#threading)). Filtering on those labels isolates SDK activity from host activity when triaging crashes, hangs, or CPU traces in Instruments.

### Sample app

A minimal integration is provided in [`SampleApp/`](SampleApp/). Use it as a reference for how to wire the SDK into an app, the same pattern shown in [Quick start](#quick-start): build a `PartnerConfig`, build a `ProviderConfig`, call `ID5SDK.initialize(config:)`, attach a listener.

The sample is not a typical end-user app. It is built as an inspection / debugging surface: it shows the delivered `ID5Id`, the consent snapshot the SDK observed, the timing of the fetch and the cache state. Useful when verifying a fresh integration end to end, or when reproducing an issue against a staging environment. It also ships `ScenePhaseRefreshGate` as a reference `RefreshGate` implementation observing `UIScene.willEnterForegroundNotification` / `didEnterBackgroundNotification`.

#### Build

The sample uses `xcodegen` for the project file and CocoaPods for the CMP (`InMobiCMP`):

```bash
cd SampleApp
xcodegen generate
pod install
open SampleApp.xcworkspace
```

Re-run `pod install` after every `xcodegen generate`; regeneration wipes the CocoaPods workspace integration.

Once a partner id has been issued, plug it into the sample's `PartnerConfig(partnerId: ...)` and run on a device or simulator to validate the round-trip with real ID5 traffic before integrating into the host app.

## License

Apache License 2.0, see [LICENSE](LICENSE).

## Local development

Open the project in Xcode (recommended, handles SPM and the test toolchain out of the box): `open Package.swift`. From the command line:

```sh
# build the SDK
swift build

# unit tests only
swift test --filter "ID5SDKCoreTests|ID5SDKPrebidAdapterTests"

# Prebid adapter tests against Prebid Mobile, on an iOS simulator
ID5_SDK_PREBID_TRAIT=1 xcodebuild test -scheme ID5SDK-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:ID5SDKPrebidAdapterTests

# integration tests (in-process Hummingbird stub server)
swift test --filter "IntegrationTests"

# lint
swiftlint lint --strict

# run the sample app
cd SampleApp && xcodegen generate && pod install && open SampleApp.xcworkspace
```
