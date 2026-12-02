import Foundation
#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif

/// App Tracking Transparency status as observed by the SDK.
///
/// Mirrors `ATTrackingManager.AuthorizationStatus`, restated as an SDK-owned type so the
/// public surface does not depend on the `AppTrackingTransparency` framework being available
/// at the call site (e.g. on Linux CI, in tests).
public enum ATTStatus: Sendable, Equatable {
    /// The user has not yet been prompted, or the prompt is in flight.
    case notDetermined

    /// The user authorised tracking. IDFA is readable.
    case authorized

    /// The user denied tracking. IDFA reads return the zero UUID.
    case denied

    /// Tracking is restricted by the system (e.g. parental controls). IDFA reads return the
    /// zero UUID.
    case restricted

    var isFinal: Bool {
        switch self {
        case .notDetermined:
            return false
        case .authorized, .denied, .restricted:
            return true
        }
    }
}

/// Source of the App Tracking Transparency status. The SDK reads the status before each
/// fetch; it does **not** present the ATT prompt itself.
///
/// The default provider (``ATTStatusProviders/system()``) reads
/// `ATTrackingManager.trackingAuthorizationStatus`. Use a custom provider when the host
/// already tracks the ATT lifecycle and prefers to feed it to the SDK explicitly, or in tests
/// where the `AppTrackingTransparency` framework is unavailable.
///
/// The provider must be safe to call from any thread and must return quickly.
public protocol ATTStatusProvider: Sendable {
    /// The current ATT status.
    func currentStatus() -> ATTStatus
}

#if canImport(AppTrackingTransparency)
internal struct SystemATTStatusProvider: ATTStatusProvider {
    func currentStatus() -> ATTStatus {
        switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized:
            return .authorized
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }
}
#else
internal struct SystemATTStatusProvider: ATTStatusProvider {
    func currentStatus() -> ATTStatus { .notDetermined }
}
#endif

internal struct ConstantATTStatusProvider: ATTStatusProvider {
    let status: ATTStatus
    func currentStatus() -> ATTStatus { status }
}

/// Built-in ``ATTStatusProvider`` factories.
public enum ATTStatusProviders {

    /// Default provider: reads live `ATTrackingManager.trackingAuthorizationStatus` from the
    /// system on every call.
    public static func system() -> any ATTStatusProvider {
        return SystemATTStatusProvider()
    }

    /// Returns a fixed status on every read. Useful for testing or when the host app
    /// controls the ATT lifecycle and prefers to expose it explicitly to the SDK.
    public static func constant(_ status: ATTStatus) -> any ATTStatusProvider {
        return ConstantATTStatusProvider(status: status)
    }
}
