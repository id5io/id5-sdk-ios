import Foundation
import ID5SDKCore

#if Prebid && canImport(PrebidMobile)
import PrebidMobile

/// Adds the EIDs of the ID5 ID to Prebid Mobile bid requests.
///
/// Registers an `ExtendedIdProvider` plugin, which Prebid Mobile reads on every bid request.
///
/// ```swift
/// let id5 = ID5SDK.initialize(config: providerConfig)
/// ID5Prebid.register(id5)
/// ```
///
/// A provider replaced through ``ID5SDK/reset()`` and ``ID5SDK/initialize(config:)`` has to be
/// registered again.
public enum ID5Prebid {
    private static let lock = NSLock()
    private static var plugin: ID5ExtendedIdProvider?

    /// Starts adding the EIDs of the ID5 ID delivered by `provider` to Prebid Mobile bid requests.
    /// Replaces the provider of an earlier call.
    public static func register(_ provider: any ID5IdProvider) {
        lock.lock()
        defer { lock.unlock() }
        removePlugin()
        let newPlugin = ID5ExtendedIdProvider(id5IdProvider: provider)
        Prebid.register(newPlugin, as: .extendedIds)
        plugin = newPlugin
    }

    /// Stops adding ID5 EIDs to Prebid Mobile bid requests. No-op when nothing is registered.
    public static func unregister() {
        lock.lock()
        defer { lock.unlock() }
        removePlugin()
    }

    private static func removePlugin() {
        guard let current = plugin else { return }
        plugin = nil
        Prebid.unregister(current, as: .extendedIds)
    }
}

#else

/// Adds the EIDs of the ID5 ID to Prebid Mobile bid requests.
@available(
    *,
    unavailable,
    message: "ID5Prebid requires iOS and the \"Prebid\" package trait of the ID5 SDK package."
)
public enum ID5Prebid {
    public static func register(_ provider: any ID5IdProvider) {}

    public static func unregister() {}
}

#endif
