import SwiftUI

struct DealDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let dealID: String
    @State private var editing = false
    @State private var reminding = false
    @State private var confirmingDelete = false
    @State private var feedback = 0

    private var deal: Deal? { store.deals.first { $0.id == dealID } }

    var body: some View {
        ScrollView {
            if let deal {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        StatusBadge(title: deal.isComplete ? "All wrapped up" : deal.status, color: EZTheme.statusColor(deal))
                        Text(deal.customerName).font(.system(.largeTitle, design: .rounded).weight(.bold))
                        Text("\(deal.stockNumber.isEmpty ? "No stock number" : "Stock #" + deal.stockNumber) · \(deal.vehicleType)")
                            .font(.subheadline).foregroundStyle(EZTheme.muted)
                    }
                    EZCard {
                        HStack {
                            dateColumn("SOLD", date: deal.saleDate, symbol: "checkmark.seal")
                            Spacer()
                            Rectangle().fill(EZTheme.border).frame(width: 1, height: 48)
                            Spacer()
                            dateColumn("DELIVERY", date: deal.deliveryDate, symbol: "key.horizontal")
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            SectionHeading(title: "From sold to done")
                            Text("\(deal.completedCount) / 7").font(.subheadline.weight(.semibold)).foregroundStyle(EZTheme.accent)
                        }
                        VStack(spacing: 0) {
                            ForEach(ChecklistItem.allCases, id: \.self) { item in
                                Button {
                                    Task {
                                        if await store.toggleChecklist(dealID: dealID, item: item) { feedback += 1 }
                                    }
                                } label: {
                                    HStack(spacing: 15) {
                                        Image(systemName: item.symbolName).foregroundStyle(deal.value(for: item) ? EZTheme.accent : EZTheme.muted).frame(width: 24)
                                        Text(item.title).font(.body.weight(.medium)).foregroundStyle(deal.value(for: item) ? .white : EZTheme.muted)
                                        Spacer()
                                        Image(systemName: deal.value(for: item) ? "checkmark.circle.fill" : "circle")
                                            .font(.title2).foregroundStyle(deal.value(for: item) ? EZTheme.accent : EZTheme.muted.opacity(0.5))
                                    }.padding(.horizontal, 18).padding(.vertical, 17).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).disabled(store.isMutating)
                                .accessibilityLabel("\(item.title), \(deal.value(for: item) ? "complete" : "incomplete")")
                                .accessibilityHint("Double tap to change this step")
                                .accessibilityIdentifier("checklist_\(String(describing: item))")
                                if item != ChecklistItem.allCases.last { Divider().overlay(EZTheme.border).padding(.leading, 56) }
                            }
                        }.background(EZTheme.surface).clipShape(RoundedRectangle(cornerRadius: 20))
                        Text(store.isDemo ? "Changes stay in this demo." : "Updates are saved to your ezDealTrack account.")
                            .font(.caption).foregroundStyle(EZTheme.muted)
                    }
                    if !deal.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeading(title: "The details that matter")
                            EZCard { Text(deal.notes).font(.body).textSelection(.enabled) }
                        }
                    }
                    if !deal.isDelivered {
                        Button { reminding = true } label: {
                            Label("Set a delivery reminder", systemImage: "bell.badge")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                                .background(EZTheme.accent.opacity(0.09)).clipShape(RoundedRectangle(cornerRadius: 16))
                        }.disabled(store.isDemo)
                        if store.isDemo { Text("Reminders are available when you sign in to your account.").font(.caption).foregroundStyle(EZTheme.muted) }
                    }
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Label("Delete deal", systemImage: "trash").font(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
                    }.disabled(store.isMutating)
                }.padding(20)
            } else {
                EmptyCard(symbol: "tray", title: "This deal is no longer here", message: "It may have been deleted from another device. Go back to your deals.").padding(20)
            }
        }
        .navigationTitle("Deal details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if deal != nil { Button("Edit") { editing = true }.disabled(store.isMutating).accessibilityIdentifier("editDealButton") }
            }
        }
        .sheet(isPresented: $editing) { if let deal { DealEditor(deal: deal, isNew: false) } }
        .sheet(isPresented: $reminding) { if let deal { ReminderSheet(deal: deal) } }
        .confirmationDialog("Delete this deal?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete deal", role: .destructive) {
                Task { if let deal, await store.deleteDeal(deal) { dismiss() } }
            }
            Button("Cancel", role: .cancel) { }
        } message: { Text("This removes the deal from both the app and the website. This cannot be undone.") }
        .sensoryFeedback(.success, trigger: feedback)
        .refreshable { await store.refresh() }
        .ezScreen()
    }

    private func dateColumn(_ title: String, date: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol).font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(EZTheme.muted)
            Text(date.isEmpty ? "Not scheduled" : DateOnly.display(date)).font(.subheadline.weight(.semibold))
        }
    }
}
