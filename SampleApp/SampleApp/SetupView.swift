import SwiftUI

/// Pre-init setup screen: collects partner / signals input before the SDK initializes.
/// The host app calls `onContinue` once the tester accepts the form; the parent (in
/// `SampleApp`) then starts the CMP and calls `ID5SDK.initialize(...)` with the supplied
/// values.
struct SetupView: View {

    var onContinue: (_ partnerId: Int, _ email: String, _ phone: String, _ partnerUserId: String) -> Void

    @State private var partnerIdRaw = "173"
    @State private var email = "test@id5.io"
    @State private var phone = "+48000000000"
    @State private var partnerUserId = ""
    @State private var partnerIdError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Partner") {
                    TextField("Partner ID *", text: $partnerIdRaw)
                        .keyboardType(.numberPad)
                    if let err = partnerIdError {
                        Text(err).foregroundStyle(.red).font(.caption)
                    }
                }
                Section("Signals (optional)") {
                    clearable("Email", text: $email, keyboard: .emailAddress)
                    clearable("Phone", text: $phone, keyboard: .phonePad)
                    clearable("Partner User ID", text: $partnerUserId, keyboard: .default)
                }
            }
            .navigationTitle("ID5 SDK Setup")
            .safeAreaInset(edge: .bottom) {
                Button {
                    submit()
                } label: {
                    Text("Start CMP and initialize")
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.borderedProminent)
                .padding()
            }
        }
    }

    @ViewBuilder
    private func clearable(_ label: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        HStack {
            TextField(label, text: text)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func submit() {
        guard let id = Int(partnerIdRaw.trimmingCharacters(in: .whitespaces)), id > 0 else {
            partnerIdError = "Must be a positive integer"
            return
        }
        partnerIdError = nil
        onContinue(
            id,
            email.trimmingCharacters(in: .whitespaces),
            phone.trimmingCharacters(in: .whitespaces),
            partnerUserId.trimmingCharacters(in: .whitespaces)
        )
    }
}
