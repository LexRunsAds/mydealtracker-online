import SwiftUI

struct DealEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Deal
    @State private var hasDeliveryDate: Bool
    @State private var validation: String?
    @State private var confirmingDiscard = false
    @State private var confirmingReload = false
    private let original: Deal
    let isNew: Bool

    init(deal: Deal, isNew: Bool) {
        self.original = deal
        self.isNew = isNew
        _draft = State(initialValue: deal)
        _hasDeliveryDate = State(initialValue: !deal.deliveryDate.isEmpty)
    }

    private var changed: Bool { draft != original }
    private var savedVersionChanged: Bool {
        !isNew && store.deals.first(where: { $0.id == draft.id }).map { $0.updatedAt != draft.updatedAt } == true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Customer name", text: $draft.customerName).textContentType(.name).accessibilityIdentifier("customerNameField")
                    TextField("Stock number", text: $draft.stockNumber).textInputAutocapitalization(.characters).autocorrectionDisabled().accessibilityIdentifier("stockNumberField")
                    Picker("Vehicle", selection: $draft.vehicleType) {
                        Text("New").tag("New")
                        Text("Pre-Owned").tag("Pre-Owned")
                    }
                    DatePicker("Sale date", selection: dateBinding(\.saleDate), displayedComponents: .date)
                } header: { Text("The deal") } footer: { Text("The sale date determines the month this deal appears in.") }

                Section("Delivery") {
                    Toggle("Set a delivery date", isOn: $hasDeliveryDate)
                        .onChange(of: hasDeliveryDate) { _, enabled in
                            if !enabled { draft.deliveryDate = "" }
                            else if draft.deliveryDate.isEmpty { draft.deliveryDate = DateOnly.string(Date()) }
                        }
                    if hasDeliveryDate { DatePicker("Delivery date", selection: dateBinding(\.deliveryDate), displayedComponents: .date) }
                    Picker("Status", selection: Binding(get: { draft.status }, set: { status in
                        draft.status = status
                        draft.delivered = status == "Delivered"
                    })) {
                        Text("Pending Delivery").tag("Pending Delivery")
                        Text("Delivered").tag("Delivered")
                        Text("Holding").tag("Holding")
                        Text("Issue / Needs Attention").tag("Issue / Needs Attention")
                    }
                }

                Section("Your checklist") {
                    ForEach(ChecklistItem.allCases, id: \.self) { item in
                        Toggle(isOn: Binding(get: { draft.value(for: item) }, set: { draft.set(item, to: $0) })) {
                            Label(item.title, systemImage: item.symbolName)
                        }
                    }
                }

                Section {
                    TextEditor(text: $draft.notes).frame(minHeight: 110).accessibilityLabel("Deal notes")
                    Text("\(draft.notes.count) / 1,000 characters")
                        .font(.caption).foregroundStyle(draft.notes.count > 1000 ? .red : EZTheme.muted)
                } header: { Text("Notes") } footer: { Text("Add useful next steps. Keep passwords, payment details, and sensitive customer documents out of your notes.") }

                if let message = validation ?? store.error { Section { InlineError(message: message) }.listRowBackground(Color.clear) }
                if savedVersionChanged {
                    Section {
                        Button("Load latest saved version") { confirmingReload = true }
                    } footer: { Text("This deal changed elsewhere. Your draft is still here. Reload the saved version before applying your changes again.") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(EZTheme.background)
            .navigationTitle(isNew ? "New sold deal" : "Edit deal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { confirmingDiscard = true } else { dismiss() } }.disabled(store.isMutating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if store.isMutating { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }.disabled(store.isMutating).accessibilityIdentifier("saveDealButton")
                }
            }
            .interactiveDismissDisabled(changed || store.isMutating)
            .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) { }
            }
            .confirmationDialog("Replace your draft with the saved deal?", isPresented: $confirmingReload, titleVisibility: .visible) {
                Button("Load saved deal", role: .destructive) {
                    if let saved = store.deals.first(where: { $0.id == draft.id }) {
                        draft = saved; hasDeliveryDate = !saved.deliveryDate.isEmpty; store.clearError()
                    }
                }
                Button("Keep my draft", role: .cancel) { }
            }
        }.onAppear { store.clearError() }
    }

    private func dateBinding(_ keyPath: WritableKeyPath<Deal, String>) -> Binding<Date> {
        Binding(get: { DateOnly.parse(draft[keyPath: keyPath]) ?? Date() }, set: { draft[keyPath: keyPath] = DateOnly.string($0) })
    }

    private func save() async {
        validation = nil
        draft.customerName = draft.customerName.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.stockNumber = draft.stockNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.customerName.isEmpty else { validation = "Enter a customer name."; return }
        guard draft.customerName.count <= 120, draft.stockNumber.count <= 40, draft.notes.count <= 1000 else {
            validation = "Use up to 120 characters for the customer, 40 for the stock number, and 1,000 for notes."; return
        }
        guard DateOnly.parse(draft.saleDate) != nil else { validation = "Choose a valid sale date."; return }
        if !hasDeliveryDate { draft.deliveryDate = "" }
        if await store.saveDeal(draft, isNew: isNew) { dismiss() }
    }
}
