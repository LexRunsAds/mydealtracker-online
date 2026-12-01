import SwiftUI

struct DealsView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var showNewDeal: Bool
    @State private var month = DateOnly.month(Date())
    @State private var search = ""
    @State private var filter = "All"
    private let filters = ["All", "Open", "Delivered", "Paid", "Attention"]

    private var selected: [Deal] {
        let base = search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? DealQueries.selectedMonth(deals: store.deals, month: month)
            : DealQueries.search(deals: store.deals, query: search)
        return base.filter(matchesFilter)
    }
    private var older: [Deal] {
        guard search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return DealQueries.previousPending(deals: store.deals, month: month, now: Date()).filter(matchesFilter)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Your deals.").font(.system(.largeTitle, design: .rounded).weight(.bold))
                        Text("\(store.deals.count) tracked. Every detail in reach.").font(.subheadline).foregroundStyle(EZTheme.muted)
                    }
                    Spacer()
                    Button { showNewDeal = true } label: {
                        Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(EZTheme.background)
                            .frame(width: 46, height: 46).background(EZTheme.accent).clipShape(Circle())
                    }.accessibilityLabel("Add a sold deal").accessibilityIdentifier("addDealFromList")
                }
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(EZTheme.muted)
                    TextField("Search stock #, customer, notes…", text: $search)
                        .font(.subheadline).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("dealSearch")
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(EZTheme.muted) }.accessibilityLabel("Clear search")
                    }
                }.padding(14).background(EZTheme.surface).clipShape(RoundedRectangle(cornerRadius: 14))
                if search.isEmpty { MonthPicker(month: $month, deals: store.deals) }
                else { Text("Searching every month").font(.caption).foregroundStyle(EZTheme.accent) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filters, id: \.self) { item in
                            Button { filter = item } label: {
                                Text(item).font(.subheadline.weight(.medium))
                                    .foregroundStyle(filter == item ? EZTheme.background : EZTheme.muted)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(filter == item ? EZTheme.accent : EZTheme.surface).clipShape(Capsule())
                            }.accessibilityAddTraits(filter == item ? .isSelected : [])
                        }
                    }
                }
                if selected.isEmpty && older.isEmpty {
                    EmptyCard(symbol: search.isEmpty ? "square.stack.3d.up" : "magnifyingglass", title: search.isEmpty ? "A fresh page" : "No matching deals", message: search.isEmpty ? "Add a sold deal to start tracking every step through delivery." : "Try a different stock number, customer name, or note.")
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(selected) { deal in
                            NavigationLink { DealDetailView(dealID: deal.id) } label: { DealRow(deal: deal) }.buttonStyle(.plain)
                        }
                    }
                    if !older.isEmpty {
                        SectionHeading(title: "Still in motion", subtitle: "Pending deliveries from earlier months.", count: older.count)
                        LazyVStack(spacing: 12) {
                            ForEach(older) { deal in
                                NavigationLink { DealDetailView(dealID: deal.id) } label: { DealRow(deal: deal) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }.padding(20).padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.refresh() }
        .accessibilityIdentifier("dealsScreen")
    }

    private func matchesFilter(_ deal: Deal) -> Bool {
        switch filter {
        case "Open": return !deal.isDelivered
        case "Delivered": return deal.isDelivered
        case "Paid": return deal.paid
        case "Attention": return deal.status == "Issue / Needs Attention" || (deal.isDelivered && !deal.paid)
        default: return true
        }
    }
}

struct DealCollectionView: View {
    @EnvironmentObject private var store: AppStore
    let title: String
    let dealIDs: [String]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(store.deals.filter { dealIDs.contains($0.id) }) { deal in
                    NavigationLink { DealDetailView(dealID: deal.id) } label: { DealRow(deal: deal) }.buttonStyle(.plain)
                }
            }.padding(20)
        }.navigationTitle(title).ezScreen()
    }
}
