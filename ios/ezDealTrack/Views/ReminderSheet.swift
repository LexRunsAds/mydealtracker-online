import SwiftUI

struct ReminderSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let deal: Deal
    @State private var date = Date().addingTimeInterval(3600)
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Remind me", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                } footer: {
                    Text("A private reminder on this iPhone. Customer information stays out of the notification. Reminders do not sync to other devices or automatically move when the delivery date changes.")
                }
                Section {
                    Button("Set reminder") {
                        guard let userID = store.user?.id, !store.isDemo else { return }
                        saving = true
                        Task {
                            do { try await ReminderService.schedule(userID: userID, dealID: deal.id, date: date); dismiss() }
                            catch { self.error = error.localizedDescription }
                            saving = false
                        }
                    }.disabled(saving)
                    Button("Remove existing reminder", role: .destructive) {
                        if let userID = store.user?.id { ReminderService.remove(userID: userID, dealID: deal.id) }
                        dismiss()
                    }.disabled(saving)
                }
                if let error { Section { InlineError(message: error) } }
            }
            .scrollContentBackground(.hidden).background(EZTheme.background)
            .navigationTitle("Delivery reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) } }
        }
        .onAppear {
            if let delivery = DateOnly.parse(deal.deliveryDate), let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: delivery), morning > Date() { date = morning }
        }
    }
}
