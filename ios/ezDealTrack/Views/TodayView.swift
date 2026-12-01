import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var showNewDeal: Bool

    private var today: String { DateOnly.string(Date()) }
    private var dayTasks: [DailyTask] { store.tasks.filter { $0.taskDate == today } }
    private var metrics: DealMetrics {
        DealQueries.metrics(deals: store.deals, month: DateOnly.month(Date()), goal: store.monthlyGoal, now: Date())
    }
    private var dueToday: [Deal] { store.deals.filter { $0.deliveryDate == today && !$0.isDelivered } }
    private var overdue: [Deal] {
        store.deals.filter { !$0.deliveryDate.isEmpty && $0.deliveryDate < today && !$0.isDelivered }
            .sorted { $0.deliveryDate < $1.deliveryDate }
    }
    private var attention: [Deal] {
        store.deals.filter { $0.status == "Issue / Needs Attention" || ($0.isDelivered && !$0.paid) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                        .font(.caption.weight(.semibold)).tracking(1.6).foregroundStyle(EZTheme.muted)
                    Text("Let's make today count,\n\(store.user?.firstName ?? "there").")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                GoalCard(metrics: metrics, month: DateOnly.month(Date()))
                HStack(alignment: .top, spacing: 10) {
                    MetricTile(title: "Sold this month", value: metrics.sold, symbol: "car.side.fill")
                    MetricTile(title: "Due today", value: dueToday.count, symbol: "key.fill", color: EZTheme.blue)
                    MetricTile(title: "Open items", value: metrics.openItems, symbol: "checklist", color: EZTheme.amber)
                }.fixedSize(horizontal: false, vertical: true)
                Button { showNewDeal = true } label: {
                    Label("Add a sold deal", systemImage: "plus.circle.fill")
                }.buttonStyle(EZPrimaryButton()).accessibilityIdentifier("addDealButton")

                if !overdue.isEmpty || !attention.isEmpty {
                    VStack(alignment: .leading, spacing: 13) {
                        SectionHeading(title: "First things first", subtitle: "A little follow-through goes a long way.")
                        if !overdue.isEmpty {
                            priorityRow(title: "Overdue deliveries", subtitle: "\(overdue.count) waiting for the next step", symbol: "clock.badge.exclamationmark", deals: overdue, color: EZTheme.amber)
                        }
                        if !attention.isEmpty {
                            priorityRow(title: "Needs a closer look", subtitle: "Issues and delivered deals awaiting payment", symbol: "flag.fill", deals: attention, color: EZTheme.blue)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "Today's deliveries", count: dueToday.count)
                    if dueToday.isEmpty {
                        EmptyCard(symbol: "key.horizontal", title: "Room to get ahead", message: "No deliveries scheduled for today. Check Agenda for what's coming up.")
                    } else {
                        ForEach(dueToday.prefix(4)) { deal in
                            NavigationLink { DealDetailView(dealID: deal.id) } label: { DealRow(deal: deal) }.buttonStyle(.plain)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "Your daily plan", subtitle: "Keep the next action clear.", count: dayTasks.filter { !$0.completed }.count)
                    TaskComposer(date: today)
                    ForEach(dayTasks.prefix(5)) { task in TaskRow(task: task) }
                }
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    if store.isDemo { Text("Fictional data · changes stay in this demo") }
                    else if let synced = store.lastSynced { Text("Updated \(synced.formatted(.dateTime.hour().minute())) · pull to refresh") }
                    else { Text("Pull to refresh your workspace") }
                }.font(.caption2).foregroundStyle(EZTheme.muted).frame(maxWidth: .infinity)
            }.padding(20).padding(.bottom, 16)
        }
        .refreshable { await store.refresh() }
        .task { if store.taskDate != today { await store.loadTasks(for: today) } }
        .accessibilityIdentifier("todayScreen")
    }

    private func priorityRow(title: String, subtitle: String, symbol: String, deals: [Deal], color: Color) -> some View {
        NavigationLink {
            DealCollectionView(title: title, dealIDs: deals.map(\.id))
        } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 26)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.caption).foregroundStyle(EZTheme.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 3)
                Text("\(deals.count)").font(.title3.weight(.semibold)).foregroundStyle(color)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(EZTheme.muted)
            }.padding(17).background(EZTheme.surface).clipShape(RoundedRectangle(cornerRadius: 17))
        }.buttonStyle(.plain)
    }
}

struct GoalCard: View {
    let metrics: DealMetrics
    let month: String

    var body: some View {
        EZCard(highlighted: true) {
            HStack(spacing: 15) {
                VStack(alignment: .leading, spacing: 11) {
                    Text("YOUR MONTH. YOUR MOMENT.")
                        .font(.system(.caption2, design: .rounded).weight(.semibold)).tracking(1.1).foregroundStyle(EZTheme.accent)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(metrics.paid)").font(.system(size: 45, weight: .bold, design: .rounded))
                        Text("/ \(metrics.goal)").font(.title2.weight(.medium)).foregroundStyle(EZTheme.muted)
                    }.monospacedDigit()
                    Text("paid units · \(DateOnly.monthLabel(month))").font(.caption).foregroundStyle(EZTheme.muted)
                    if metrics.paid >= metrics.goal {
                        Label("Goal reached", systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold)).foregroundStyle(EZTheme.accent)
                    } else {
                        Text("\(max(0, metrics.goal - metrics.paid)) more to your goal")
                            .font(.caption.weight(.medium)).foregroundStyle(EZTheme.accent)
                    }
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle().stroke(EZTheme.accent.opacity(0.10), lineWidth: 8)
                    Circle().trim(from: 0, to: metrics.progress)
                        .stroke(EZTheme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 4) {
                        Text("\(Int((metrics.progress * 100).rounded()))%").font(.system(.title3, design: .rounded).weight(.bold))
                        Text("TO GOAL").font(.system(size: 8, weight: .semibold)).tracking(1).foregroundStyle(EZTheme.muted)
                    }
                }.frame(width: 87, height: 87).accessibilityHidden(true)
            }
        }.accessibilityElement(children: .combine)
    }
}
