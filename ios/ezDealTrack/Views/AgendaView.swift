import SwiftUI

struct AgendaView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedDate = Date()
    @State private var showingCalendar = false
    private var dateKey: String { DateOnly.string(selectedDate) }
    private var dayTasks: [DailyTask] { store.tasks.filter { $0.taskDate == dateKey } }
    private var deliveries: [Deal] {
        store.deals.filter { $0.deliveryDate == dateKey }.sorted {
            if $0.isDelivered != $1.isDelivered { return !$0.isDelivered }
            return $0.customerName < $1.customerName
        }
    }
    private var outstanding: [Deal] { DealQueries.outstandingDeals(deals: store.deals) }
    private var week: [Date] {
        let calendar = DateOnly.calendar()
        let weekday = calendar.component(.weekday, from: selectedDate)
        let start = calendar.date(byAdding: .day, value: 1 - weekday, to: selectedDate) ?? selectedDate
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("A day with a plan.").font(.system(.largeTitle, design: .rounded).weight(.bold))
                    Text("Make room for the work that moves you forward.").font(.subheadline).foregroundStyle(EZTheme.muted)
                }
                HStack {
                    Button { moveWeek(-1) } label: { Image(systemName: "chevron.left").frame(width: 40, height: 40) }.accessibilityLabel("Previous week")
                    Spacer()
                    Button { showingCalendar = true } label: {
                        HStack(spacing: 8) {
                            Text(selectedDate.formatted(.dateTime.month(.wide).year()))
                            Image(systemName: "chevron.down").font(.caption)
                        }.font(.headline).foregroundStyle(.white)
                    }.accessibilityLabel("Choose a date")
                    Spacer()
                    Button { moveWeek(1) } label: { Image(systemName: "chevron.right").frame(width: 40, height: 40) }.accessibilityLabel("Next week")
                }
                HStack(spacing: 5) {
                    ForEach(week, id: \.self) { day in
                        let isSelected = DateOnly.string(day) == dateKey
                        let sold = store.deals.filter { $0.saleDate == DateOnly.string(day) }.count
                        Button { selectedDate = day } label: {
                            VStack(spacing: 12) {
                                Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption)
                                Text(day.formatted(.dateTime.day())).font(.system(.headline, design: .rounded))
                                Text(sold > 0 ? "\(sold)" : "·").font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(isSelected ? EZTheme.background : EZTheme.muted)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(isSelected ? EZTheme.accent : EZTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                        }
                        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(sold) deals sold")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                HStack {
                    Text("Numbers below each day show deals sold.").font(.caption2).foregroundStyle(EZTheme.muted)
                    Spacer()
                    if dateKey != DateOnly.string(Date()) { Button("Today") { selectedDate = Date() }.font(.caption.weight(.semibold)) }
                }

                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "Deliveries", subtitle: selectedDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), count: deliveries.count)
                    if deliveries.isEmpty {
                        EmptyCard(symbol: "key.horizontal", title: "No handoffs scheduled", message: "Set a delivery date on a deal and it will appear here.")
                    } else {
                        ForEach(deliveries) { deal in
                            NavigationLink { DealDetailView(dealID: deal.id) } label: { DealRow(deal: deal) }.buttonStyle(.plain)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "Outstanding deal items", subtitle: "All dates · includes paid and delivered deals", count: outstanding.count)
                    if outstanding.isEmpty {
                        EmptyCard(symbol: "checkmark.circle", title: "All caught up", message: "Every deal checklist is complete.")
                    } else {
                        ForEach(outstanding) { deal in
                            NavigationLink { DealDetailView(dealID: deal.id) } label: {
                                EZCard {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(deal.customerName).font(.headline).foregroundStyle(.white)
                                        Text("\(deal.stockNumber.isEmpty ? "No stock number" : deal.stockNumber) · \(deal.paid ? "Paid" : "Unpaid")")
                                            .font(.caption).foregroundStyle(EZTheme.muted)
                                        Text("Pending: " + deal.missingItems.map(\.title).joined(separator: ", "))
                                            .font(.subheadline).foregroundStyle(EZTheme.accent)
                                        Text("Open deal to update checklist").font(.caption2).foregroundStyle(EZTheme.muted)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.buttonStyle(.plain).accessibilityIdentifier("outstandingDeal_\(deal.id)")
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "Your plan", subtitle: "\(dayTasks.filter(\.completed).count) of \(dayTasks.count) complete")
                    TaskComposer(date: dateKey)
                    if dayTasks.isEmpty {
                        Text("A delivery to confirm? Paperwork to chase? Start with one clear next step.")
                            .font(.subheadline).foregroundStyle(EZTheme.muted).padding(.vertical, 8)
                    }
                    ForEach(dayTasks) { task in TaskRow(task: task) }
                }
            }.padding(20).padding(.bottom, 16)
        }
        .refreshable { await store.refresh(); await store.loadTasks(for: dateKey) }
        .task { await store.loadTasks(for: dateKey) }
        .onChange(of: selectedDate) { _, date in Task { await store.loadTasks(for: DateOnly.string(date)) } }
        .sheet(isPresented: $showingCalendar) {
            NavigationStack {
                DatePicker("Choose a day", selection: $selectedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical).padding(20)
                    .navigationTitle("Choose a day").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingCalendar = false } } }
                    .background(EZTheme.background)
            }.presentationDetents([.medium, .large])
        }
        .accessibilityIdentifier("agendaScreen")
    }

    private func moveWeek(_ direction: Int) {
        selectedDate = DateOnly.calendar().date(byAdding: .day, value: direction * 7, to: selectedDate) ?? selectedDate
    }
}

struct TaskComposer: View {
    @EnvironmentObject private var store: AppStore
    let date: String
    @State private var text = ""
    @State private var validation: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                TextField("Add your next action…", text: $text, axis: .vertical)
                    .font(.subheadline).lineLimit(1...3).submitLabel(.done)
                    .accessibilityIdentifier("taskTextField")
                Button {
                    validation = nil
                    guard text.trimmingCharacters(in: .whitespacesAndNewlines).count <= 240 else { validation = "Keep your task to 240 characters."; return }
                    Task { if await store.addTask(text: text, date: date) { text = "" } }
                } label: {
                    Image(systemName: "plus").font(.headline).foregroundStyle(EZTheme.background)
                        .frame(width: 38, height: 38).background(EZTheme.accent).clipShape(RoundedRectangle(cornerRadius: 11))
                }.disabled(store.isMutating || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Add task").accessibilityIdentifier("addTaskButton")
            }.padding(13).background(EZTheme.surface).clipShape(RoundedRectangle(cornerRadius: 17))
            if let validation { InlineError(message: validation) }
        }
    }
}

struct TaskRow: View {
    @EnvironmentObject private var store: AppStore
    let task: DailyTask
    @State private var deleting = false

    var body: some View {
        HStack(spacing: 13) {
            Button {
                Task { _ = await store.toggleTask(task) }
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(task.completed ? EZTheme.accent : EZTheme.muted)
                    Text(task.text).font(.subheadline).multilineTextAlignment(.leading)
                        .foregroundStyle(task.completed ? EZTheme.muted : .white).strikethrough(task.completed)
                    Spacer(minLength: 0)
                }.frame(minHeight: 38).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(store.isMutating)
                .accessibilityLabel("\(task.text), \(task.completed ? "complete" : "incomplete")")
            Button { deleting = true } label: {
                Image(systemName: "ellipsis").foregroundStyle(EZTheme.muted).frame(width: 30, height: 40)
            }.accessibilityLabel("Task options").disabled(store.isMutating)
        }
        .padding(.horizontal, 15).padding(.vertical, 9)
        .background(EZTheme.surface).clipShape(RoundedRectangle(cornerRadius: 16))
        .confirmationDialog("Task options", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete task", role: .destructive) { Task { _ = await store.deleteTask(task) } }
            Button("Cancel", role: .cancel) { }
        }
    }
}
