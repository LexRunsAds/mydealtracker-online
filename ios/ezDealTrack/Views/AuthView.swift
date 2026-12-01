import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var store: AppStore
    @State private var registering = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var acceptedTerms = false
    @State private var validation: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                BrandMark().frame(maxWidth: .infinity).padding(.top, 36)
                VStack(alignment: .leading, spacing: 12) {
                    Text("The sale is just\nthe beginning.")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Your deals, deliveries, and daily priorities.\nAll together. Wherever you sell.")
                        .font(.body).foregroundStyle(EZTheme.muted)
                }
                VStack(spacing: 14) {
                    if registering {
                        field("Your name") { TextField("Alex", text: $name).textContentType(.name) }
                    }
                    field("Email address") {
                        TextField("you@dealership.com", text: $email)
                            .keyboardType(.emailAddress).textContentType(.username)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("emailField")
                    }
                    field("Password") {
                        SecureField(registering ? "At least 8 characters" : "Your password", text: $password)
                            .textContentType(registering ? .newPassword : .password)
                            .accessibilityIdentifier("passwordField")
                    }
                    if registering {
                        field("Confirm password") {
                            SecureField("Enter your password again", text: $confirmation).textContentType(.newPassword)
                        }
                        Toggle(isOn: $acceptedTerms) {
                            Text("I agree to the Terms of Use and Privacy Policy linked below.")
                                .font(.caption).foregroundStyle(EZTheme.muted)
                        }.toggleStyle(.switch)
                        Text("Password reset is not available yet. Save your password securely before creating your account.")
                            .font(.caption).foregroundStyle(EZTheme.amber)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let message = validation ?? store.error { InlineError(message: message) }
                    Button {
                        Task { await submit() }
                    } label: {
                        if store.isLoading || store.isMutating { ProgressView().tint(EZTheme.background) }
                        else { HStack { Text(registering ? "Create free account" : "Sign in"); Image(systemName: "arrow.right") } }
                    }
                    .buttonStyle(EZPrimaryButton())
                    .disabled(store.isLoading || store.isMutating)
                    .accessibilityIdentifier("signInButton")
                    Button {
                        registering.toggle()
                        password = ""; confirmation = ""; validation = nil
                        store.clearError()
                    } label: {
                        Text(registering ? "Already have an account? Sign in" : "New to ezDealTrack? Create a free account")
                            .font(.subheadline).multilineTextAlignment(.center)
                    }.padding(.vertical, 6).disabled(store.isMutating || store.isLoading)
                }
                HStack {
                    Rectangle().frame(height: 1)
                    Text("TAKE A LOOK AROUND").font(.caption2.weight(.semibold)).tracking(1)
                    Rectangle().frame(height: 1)
                }.foregroundStyle(EZTheme.muted.opacity(0.6))
                Button { store.enterDemo() } label: {
                    Label("Explore the demo", systemImage: "sparkles")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                        .background(EZTheme.surface).clipShape(RoundedRectangle(cornerRadius: 16))
                }.accessibilityIdentifier("demoButton").disabled(store.isMutating || store.isLoading)
                VStack(spacing: 12) {
                    Text("Already use the website? Your existing login works here.")
                        .font(.caption).foregroundStyle(EZTheme.muted).multilineTextAlignment(.center)
                    HStack(spacing: 22) {
                        Link("Privacy", destination: URL(string: "https://ezdealtrack.com/privacy.html")!)
                        Link("Terms", destination: URL(string: "https://ezdealtrack.com/terms.html")!)
                        Link("Support", destination: URL(string: "mailto:support@ezdealtrack.com")!)
                    }.font(.caption).foregroundStyle(EZTheme.muted)
                }.frame(maxWidth: .infinity)
            }.padding(24).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(EZTheme.background)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(EZTheme.muted)
            content().font(.body).padding(15).background(EZTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(EZTheme.border, lineWidth: 1))
        }
    }

    private func submit() async {
        validation = nil
        store.clearError()
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedEmail.contains("@"), !password.isEmpty else {
            validation = "Enter your email address and password."; return
        }
        if registering {
            guard password.count >= 8, password.count <= 128 else { validation = "Use a password between 8 and 128 characters."; return }
            guard password == confirmation else { validation = "Your passwords do not match."; return }
            guard acceptedTerms else { validation = "Please agree to the Terms of Use and Privacy Policy."; return }
            if await store.register(name: name, email: trimmedEmail, password: password) { password = ""; confirmation = "" }
        } else if await store.login(email: trimmedEmail, password: password) {
            password = ""
        }
    }
}
