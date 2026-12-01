import SwiftUI
import Charts

struct ProgressScreen: View {
    @EnvironmentObject private var store: AppStore
    @State private var month = DateOnly.month(Date())
    @State private var settingGoal = false
    private var metrics: DealMetrics { DealQueries.metrics(deals: store.deals, month: month, goal: store.monthlyGoal, now: Date()) }
    private var chartPoints: [DayPoint] {
        guard let start = DateOnly.parse(month + "-01") else { return [] }
        let calendar = DateOnly.calendar()
        let days = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let count = month == DateOnly.month(Date()) ? calendar.component(.day, from: Date()) : days
        return (0..<count).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return DayPoint(date: date, sold: store.deals.filter { $0.saleDate == DateOnly.string(date) }.count)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("See your momentum.").font(.system(.largeTitle, design: .rounded).weight(.bold))
                    Text("Small wins. A stronger month.").font(.subheadline).foregroundStyle(EZTheme.muted)
                }
                HStack { MonthPicker(month: $month, deals: store.deals); Spacer(); Button("Set goal") { settingGoal = true }.font(.subheadline.weight(.medium)) }
                GoalCard(metrics: metrics, month: month)
                HStack(spacing: 10) {
                    MetricTile(title: "Sold", value: metrics.sold, symbol: "car.side.fill")
                    MetricTile(title: "Delivered", value: metrics.delivered, symbol: "key.fill", color: EZTheme.blue)
                    MetricTile(title: "Paid", value: metrics.paid, symbol: "checkmark.seal.fill")
                }.fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeading(title: "The month in motion", subtitle: "Deals sold each day")
                    EZCard {
                        Chart(chartPoints) { point in
                            BarMark(x: .value("Date", point.date, unit: .day), y: .value("Deals sold", point.sold))
                                .foregroundStyle(EZTheme.accent.gradient).cornerRadius(3)
                                .accessibilityLabel(point.date.formatted(date: .abbreviated, time: .omitted))
                                .accessibilityValue("\(point.sold) deals sold")
                        }
                        .chartYScale(domain: 0...max(3, chartPoints.map(\.sold).max() ?? 3))
                        .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day()) } }
                        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                        .frame(height: 180)
                        .accessibilityIdentifier("salesChart")
                    }
                }
                if let projection = metrics.projectedPaid, let pace = metrics.paceDelta {
                    EZCard {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("At your current pace").font(.subheadline).foregroundStyle(EZTheme.muted)
                                Text(String(format: "%.1f", projection)).font(.system(.largeTitle, design: .rounded).weight(.bold))
                                Text("projected paid units").font(.caption).foregroundStyle(EZTheme.muted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 8) {
                                Image(systemName: pace >= 0 ? "arrow.up.right" : "scope").font(.title2).foregroundStyle(EZTheme.accent)
                                Text(String(format: "%+.1f", pace)).font(.title3.weight(.semibold))
                                Text(pace >= 0 ? "ahead of goal pace" : "behind goal pace").font(.caption).foregroundStyle(EZTheme.muted)
                            }
                        }
                        Text("An estimate based on paid units and calendar days elapsed. Your actual result can change.")
                            .font(.caption2).foregroundStyle(EZTheme.muted).padding(.top, 14)
                    }
                }
                EZCard {
                    HStack {
                        Label("Total deals tracked", systemImage: "square.stack.3d.up").font(.subheadline).foregroundStyle(EZTheme.muted)
                        Spacer()
                        Text("\(store.deals.count)").font(.system(.title2, design: .rounded).weight(.semibold))
                    }
                }
                Text("Paid units are grouped by sale date, just like the website. Goal progress uses the Paid checkbox. This app does not calculate commissions.")
                    .font(.caption).foregroundStyle(EZTheme.muted)
            }.padding(20).padding(.bottom, 16)
        }
        .refreshable { await store.refresh() }
        .sheet(isPresented: $settingGoal) { GoalEditor() }
        .accessibilityIdentifier("progressScreen")
    }

    struct DayPoint: Identifiable { let date: Date; let sold: Int; var id: Date { date } }
}

struct GoalEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var goal = 15

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("\(goal) paid units", value: $goal, in: 1...100)
                        .font(.headline).accessibilityIdentifier("goalStepper")
                } header: { Text("Monthly goal") } footer: { Text("Your goal is shared with the website and applies across your monthly views.") }
                if let error = store.error { Section { InlineError(message: error) } }
            }
            .scrollContentBackground(.hidden).background(EZTheme.background)
            .navigationTitle("Set your target").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(store.isMutating) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await store.saveGoal(goal) { dismiss() } } }.disabled(store.isMutating)
                }
            }
        }.onAppear { goal = store.monthlyGoal; store.clearError() }.presentationDetents([.medium])
    }
}
