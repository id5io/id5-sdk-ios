#if Prebid && canImport(PrebidMobile)
import Foundation
import ID5SDKCore
import PrebidMobile

/// Supplies the EIDs of the most recently delivered ID5 ID to Prebid Mobile. Returns an empty
/// array while no ID5 ID is available.
final class ID5ExtendedIdProvider: NSObject, ExtendedIdProvider {
    let providerInfo = ExtendedIdProviderInfo(
        name: EidJSON.id5IdName,
        version: ID5SDK.version
    )

    private let id5IdProvider: any ID5IdProvider

    init(id5IdProvider: any ID5IdProvider) {
        self.id5IdProvider = id5IdProvider
        super.init()
    }

    func getExtendedIds() -> [ExtendedId] {
        EidJSON.objects(of: id5IdProvider.recentId5Id).compactMap { RawExtendedId(json: $0) }
    }
}
#endif
