import SwiftUI
import ID5SDKCore
import InMobiCMP

@main
struct SampleApp: App {

    @State private var state: AppState = .setup
    private static let cmpDelegate = CmpDelegate()

    enum AppState {
        case setup
        case running(viewModel: ID5ViewModel)
    }

    init() {
        ID5SDK.traceEnabled = true
    }

    var body: some Scene {
        WindowGroup {
            switch state {
            case .setup:
                SetupView { partnerId, email, phone, partnerUserId in
                    let provider = initialize(
                        partnerId: partnerId,
                        email: email,
                        phone: phone,
                        partnerUserId: partnerUserId
                    )
                    state = .running(viewModel: ID5ViewModel(provider: provider))
                }
            case .running(let viewModel):
                TabView {
                    ContentView(viewModel: viewModel)
                        .tabItem { Label("ID5", systemImage: "person.crop.circle") }
                    CmpDebugView()
                        .tabItem { Label("CMP Debug", systemImage: "shield.lefthalf.filled") }
                }
            }
        }
    }

    private func initialize(
        partnerId: Int,
        email: String,
        phone: String,
        partnerUserId: String
    ) -> any ID5IdProvider {
        let useConstantConsent = UserDefaults.standard.bool(forKey: "id5_use_constant_consent")
        if !useConstantConsent {
            Self.startInMobiCmp()
        }
        let partner = PartnerConfig(
            partnerId: partnerId,
            applicationId: "Sample-app",
            applicationVersion: "1.0.0",
            hashedEmail: email.isEmpty ? nil : HashedSignal.fromEmail(email),
            hashedPhone: phone.isEmpty ? nil : HashedSignal.fromPhone(phone),
            partnerUserId: partnerUserId.isEmpty ? nil : partnerUserId
        )
        let config = ProviderConfig(
            partner: partner,
            refreshStrategy: Self.makeRefreshStrategy(),
            consentProvider: Self.makeConsentProvider(useConstant: useConstantConsent)
        )
        return ID5SDK.initialize(config: config)
    }

    /// `-id5_use_scheduled_auto 1` enables `.scheduledAuto` with the example
    /// `ScenePhaseRefreshGate` — refreshes pause when the app is backgrounded.
    /// Default mirrors the SDK default (`.onStartOnly`).
    private static func makeRefreshStrategy() -> RefreshStrategy {
        guard UserDefaults.standard.bool(forKey: "id5_use_scheduled_auto") else {
            return .onStartOnly
        }
        return .scheduledAuto(ScenePhaseRefreshGate())
    }

    private static func startInMobiCmp() {
        ChoiceCmp.shared.startChoice(
            pcode: "p-UrALc3gby0EzF",
            delegate: cmpDelegate
        )
    }

    /// `useConstant=false` (default): real InMobi CMP via `ConsentProviders.cmp()`;
    /// InMobi is started in `init()` via `startInMobiCmp()`.
    /// `useConstant=true` (via `-id5_use_constant_consent 1`): InMobi is NOT started,
    /// consent is a hardcoded full-grant TCF (ID5 vendor 131) — useful for testing
    /// the SDK pipeline in isolation from a CMP dialog or for region-only scenarios
    /// (e.g. restricted-country 204 path).
    /// - `-id5_test_tcf <string>` → override TCF string under constant mode.
    /// - `-id5_test_purposes <string>` → override `purposeConsents` under constant mode.
    private static func makeConsentProvider(useConstant: Bool) -> any ConsentProvider {
        guard useConstant else {
            return ConsentProviders.cmp()
        }
        let defaults = UserDefaults.standard
        let tcf = defaults.string(forKey: "id5_test_tcf") ?? defaultTcfWithId5Vendor
        let purposes = defaults.string(forKey: "id5_test_purposes") ?? "1111111111"
        return ConsentProviders.constant(
            Consent(
                gdprApplies: true,
                tcfConsentString: tcf,
                purposeConsents: purposes,
                usPrivacyString: "1---",
                gppString: nil,
                gppSid: nil
            )
        )
    }

    // swiftlint:disable:next line_length
    private static let defaultTcfWithId5Vendor = "CQj44sAQj44sAEsABAENDgCMAP_AAH_AAAhoBBwAQBBgAAAA.Ig1NX_H__bX9v-X7_6ft0eY1f9_j77sQxBhfJs-4F3LvW_JwX32E7NF36tq4KmRoEu3ZBIUNtHJnUTVmxaogVrzHsakWcoTNKJ-BkkHMRe2dYCF5vm4tjeQKZ5_p_d3f52T_9_dv-39zz39Vnv3e9fuf1-Pjde5_9H_v_fRfb-_If9_7-_8v8_t_rk2_eT1__9evv__--________9_8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAE"
}
