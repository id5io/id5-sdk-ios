import Foundation
import InMobiCMP

final class CmpDelegate: NSObject, ChoiceCmpDelegate {

    func cmpDidLoad(info: PingResponse) {
        print("[CMP] Loaded — gdprApplies=\(info.gdprApplies), cmpStatus=\(info.cmpStatus)")
    }

    func cmpUIStatusChanged(info: DisplayInfo) {
        print("[CMP] UI status changed: \(info)")
    }

    func didReceiveIABVendorConsent(gdprData: GDPRData, updated: Bool) {
        print("[CMP] IAB vendor consent (updated=\(updated))")
    }

    func didReceiveNonIABVendorConsent(nonIabData: NonIABData, updated: Bool) {
        print("[CMP] non-IAB vendor consent (updated=\(updated))")
    }

    func didReceiveAdditionalConsent(acData: ACData, updated: Bool) {
        print("[CMP] additional (Google AC) consent (updated=\(updated))")
    }

    func didReceiveUSRegulationsConsent(usRegData: USRegulationsData) {
        print("[CMP] US regulations consent: \(usRegData)")
    }

    func didReceiveActionButtonTap(action: ActionButtons) {
        print("[CMP] action button: \(action)")
    }

    func userDidMoveToOtherState() {
        print("[CMP] user moved to other state (jurisdiction changed)")
    }

    func cmpDidError(error: Error) {
        print("[CMP] error: \(error.localizedDescription)")
    }
}
