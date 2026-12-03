import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var deletingAccount = false
    @State private var showingGoal = false
    @State private var signingOut = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 15) {
                        Image(systemName: "person.crop.circle.fill").font(.system(size: 42)).foregroundStyle(EZTheme.accent)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(store.user?.name?.isEmpty == false ? store.user!.name! : "Your account").font(.headline)
                            Text(store.user?.email ?? "").font(.caption).foregroundStyle(EZTheme.muted)
                        }
                    }.padding(.vertical, 8)
                    Label(store.isDemo ? "Demo · fictional data" : "Free ezDealTrack account", systemImage: "checkmark.seal")
                        .foregroundStyle(EZTheme.accent).font(.subheadline)
                }
                Section("Your workspace") {
                    Button { showingGoal = true } label: {
                        HStack { Label("Monthly goal", systemImage: "scope"); Spacer(); Text("\(store.monthlyGoal)").foregroundStyle(EZTheme.muted) }
                    }
                    Link(destination: URL(string: "https://ezdealtrack.com")!) { Label("Open the website", systemImage: "safari") }
                    Link(destination: URL(string: UIApplication.openSettingsURLString)!) { Label("Notification settings", systemImage: "bell") }
                }
                Section("Help & information") {
                    Link(destination: URL(string: "mailto:support@ezdealtrack.com")!) { Label("Contact support", systemImage: "envelope") }
                    Link(destination: URL(string: "https://ezdealtrack.com/privacy.html")!) { Label("Privacy Policy", systemImage: "hand.raised") }
                    Link(destination: URL(string: "https://ezdealtrack.com/terms.html")!) { Label("Terms of Use", systemImage: "doc.text") }
                    HStack { Text("Version"); Spacer(); Text("1.0.0 (1)").foregroundStyle(EZTheme.muted) }
                }
                Section {
                    Button { signingOut = true } label: {
                        Label(store.isDemo ? "Leave demo" : "Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    }.accessibilityIdentifier("signOutButton").disabled(store.isMutating)
                    if !store.isDemo {
                        Button(role: .destructive) { deletingAccount = true } label: { Label("Delete account", systemImage: "trash") }
                            .accessibilityIdentifier("deleteAccountButton").disabled(store.isMutating)
                    }
                } footer: {
                    Text(store.isDemo ? "Explore freely. Demo changes never reach the website." : "One account for the app and website. Your password is never stored on this iPhone. Password reset is not currently available.")
                }
            }
            .scrollContentBackground(.hidden).background(EZTheme.background)
            .navigationTitle("Your workspace").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $deletingAccount) { DeleteAccountView() }
            .sheet(isPresented: $showingGoal) { GoalEditor() }
            .confirmationDialog(store.isDemo ? "Leave the demo?" : "Sign out of this iPhone?", isPresented: $signingOut, titleVisibility: .visible) {
                Button(store.isDemo ? "Leave demo" : "Sign out", role: .destructive) {
                    Task { await store.logout(); dismiss() }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(store.isDemo ? "Your sample changes will be cleared." : "Your saved deals remain in your account. Reminders on this iPhone will be removed.")
            }
        }
    }
}

struct DeleteAccountView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @State private var finalConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Permanently delete your account", systemImage: "exclamationmark.triangle")
                        .font(.headline).foregroundStyle(.red)
                    Text("This deletes your ezDealTrack account, deals, daily tasks, and settings from both the app and website. All of your signed-in sessions will end. This cannot be undone.")
                        .font(.subheadline).foregroundStyle(EZTheme.muted)
                }
                Section("Confirm it's you") {
                    SecureField("Current password", text: $password).textContentType(.password)
                    TextField("Type DELETE", text: $confirmation).textInputAutocapitalization(.characters).autocorrectionDisabled()
                }
                Section {
                    Button("Delete my account", role: .destructive) { finalConfirmation = true }
                        .disabled(password.isEmpty || confirmation != "DELETE" || store.isMutating)
                    if store.isMutating { ProgressView("Deleting account…") }
                }
                if let error = store.error { Section { InlineError(message: error) } }
            }
            .scrollContentBackground(.hidden).background(EZTheme.background)
            .navigationTitle("Delete account").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { password = ""; dismiss() }.disabled(store.isMutating) } }
            .interactiveDismissDisabled(store.isMutating)
            .confirmationDialog("Delete your account everywhere?", isPresented: $finalConfirmation, titleVisibility: .visible) {
                Button("Permanently delete account", role: .destructive) {
                    Task {
                        if await store.deleteAccount(password: password) { password = ""; ReminderService.clearAll(); dismiss() }
                    }
                }
                Button("Keep my account", role: .cancel) { }
            }
        }.onAppear { store.clearError() }
    }
}
