import Supabase
import SwiftUI

struct EmailSignInView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model = EmailSignInModel()
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case email, password
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $model.email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .password }
                        .accessibilityIdentifier("email-sign-in-email")

                    SecureField("Password", text: $model.password)
                        .textContentType(.password)
                        .focused($focusedField, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { submit() }
                        .accessibilityIdentifier("email-sign-in-password")
                } footer: {
                    Text("Sign in with your existing Uni email and password.")
                }
                .disabled(model.isSubmitting)

                Section {
                    Button(action: submit) {
                        HStack {
                            Text(model.isSubmitting ? "Signing in…" : "Sign in")
                            Spacer()
                            if model.isSubmitting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(!model.canSubmit)
                    .accessibilityIdentifier("email-sign-in-submit")

                    if let error = model.errorMessage {
                        Text(error)
                            .foregroundStyle(UniColor.destructive)
                            .accessibilityIdentifier("email-sign-in-error")
                    }
                }
            }
            .navigationTitle("Sign in with email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(model.isSubmitting)
                }
            }
            .interactiveDismissDisabled(model.isSubmitting)
            .onDisappear { model.password = "" }
        }
    }

    private func submit() {
        guard model.canSubmit else { return }
        focusedField = nil
        Task {
            let succeeded = await model.submit { email, password in
                _ = try await supabase.auth.signIn(email: email, password: password)
            }
            if succeeded {
                // AppView observes the same client's signedIn event and routes normally.
                dismiss()
            }
        }
    }
}
