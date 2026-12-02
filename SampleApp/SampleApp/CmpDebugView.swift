import SwiftUI
import UIKit
import ID5SDKCore
import InMobiCMP

struct CmpDebugView: View {
    @State private var refreshTick = 0
    @State private var lastCopiedAt: Date?
    @State private var settingsOpen = false
    @State private var afterDismissAction: (() -> Void)?

    var body: some View {
        NavigationStack {
            Form {
                Section("Raw IAB Keys (\(iabKeys.count))") {
                    if iabKeys.isEmpty {
                        Text("(none — CMP has not written anything yet)")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(iabKeys, id: \.0) { key, value in
                            DisclosureGroup(key) {
                                Text(value)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }

                Section("Resolved Consent (ConsentProviders.cmp())") {
                    if let consent = currentConsent() {
                        LabeledContent("gdprApplies", value: describe(consent.gdprApplies))
                        LabeledContent("tcfConsentString", value: truncate(consent.tcfConsentString.raw))
                        LabeledContent("purposeConsents", value: truncate(consent.purposeConsents.raw))
                        LabeledContent("usPrivacyString", value: consent.usPrivacyString.raw ?? "nil")
                        LabeledContent("gppString", value: truncate(consent.gppString.raw))
                        LabeledContent("gppSid", value: consent.gppSid.raw ?? "nil")
                        LabeledContent("canAccessDevice()", value: consent.canAccessDevice().description)
                    } else {
                        Text("nil — CMP not ready (one of R1-R4 fired)")
                            .foregroundStyle(.secondary)
                    }
                }

            }
            .id(refreshTick)
            .navigationTitle("CMP Debug")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        settingsOpen = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                    .sheet(
                        isPresented: $settingsOpen,
                        onDismiss: {
                            let action = afterDismissAction
                            afterDismissAction = nil
                            action?()
                        },
                        content: {
                            settingsPopover
                                .presentationDetents([.medium])
                                .presentationDragIndicator(.visible)
                        }
                    )
                }
            }
        }
    }

    private var settingsPopover: some View {
        Form {
            Section("CMP actions") {
                Button {
                    afterDismissAction = {
                        ChoiceCmp.shared.forceDisplayUI()
                        refresh()
                    }
                    settingsOpen = false
                } label: {
                    Label("Force Show Dialog", systemImage: "rectangle.portrait.and.arrow.right")
                }
                Button {
                    copySnapshot()
                    settingsOpen = false
                } label: {
                    Label("Copy Snapshot to Clipboard", systemImage: "doc.on.doc")
                }
                Button(role: .destructive) {
                    afterDismissAction = { resetCmp() }
                    settingsOpen = false
                } label: {
                    Label("Reset CMP (clear IAB* keys)", systemImage: "trash")
                }
            }
            Section("Info") {
                LabeledContent("InMobi SDK") {
                    Text(ChoiceCmp.shared.sdkVersion)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Bundle ID") {
                    Text(Bundle.main.bundleIdentifier ?? "?")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                if let lastCopiedAt {
                    LabeledContent("Last copy") {
                        Text(lastCopiedAt.formatted(date: .omitted, time: .standard))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Data

    private var iabKeys: [(String, String)] {
        UserDefaults.standard.dictionaryRepresentation()
            .filter { $0.key.hasPrefix("IAB") }
            .sorted { $0.key < $1.key }
            .map { ($0.key, formatValue($0.value)) }
    }

    private func currentConsent() -> Consent? {
        _ = refreshTick
        return ConsentProviders.cmp().getConsent()
    }

    private func refresh() {
        refreshTick &+= 1
    }

    // MARK: - Actions

    private func resetCmp() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("IAB") {
            defaults.removeObject(forKey: key)
        }
        ChoiceCmp.shared.forceDisplayUI()
        refresh()
    }

    private func copySnapshot() {
        var lines: [String] = []
        lines.append("=== CMP snapshot — \(Date().ISO8601Format()) ===")
        lines.append("Bundle: \(Bundle.main.bundleIdentifier ?? "?")")
        lines.append("InMobi SDK: \(ChoiceCmp.shared.sdkVersion)")
        lines.append("")
        lines.append("--- Raw IAB Keys ---")
        if iabKeys.isEmpty {
            lines.append("(empty)")
        } else {
            for (key, value) in iabKeys {
                lines.append("\(key) = \(value)")
            }
        }
        lines.append("")
        lines.append("--- Resolved Consent ---")
        if let consent = currentConsent() {
            lines.append("gdprApplies: \(describe(consent.gdprApplies))")
            lines.append("tcfConsentString: \(consent.tcfConsentString.raw ?? "nil")")
            lines.append("purposeConsents: \(consent.purposeConsents.raw ?? "nil")")
            lines.append("usPrivacyString: \(consent.usPrivacyString.raw ?? "nil")")
            lines.append("gppString: \(consent.gppString.raw ?? "nil")")
            lines.append("gppSid: \(consent.gppSid.raw ?? "nil")")
            lines.append("canAccessDevice: \(consent.canAccessDevice())")
        } else {
            lines.append("nil — CMP not ready")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        lastCopiedAt = Date()
    }

    // MARK: - Formatting

    private func formatValue(_ value: Any) -> String {
        if let str = value as? String { return "\"\(str)\"" }
        if let int = value as? Int { return String(int) }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        return String(describing: value)
    }

    private func describe(_ value: Bool?) -> String {
        guard let value else { return "nil" }
        return value ? "true" : "false"
    }

    private func truncate(_ value: String?, max: Int = 32) -> String {
        guard let value else { return "nil" }
        if value.count <= max { return value }
        return String(value.prefix(max)) + "…(\(value.count) chars)"
    }
}

#Preview {
    CmpDebugView()
}
