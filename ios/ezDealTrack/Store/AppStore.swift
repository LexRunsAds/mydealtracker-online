import Foundation
import Combine

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var user: AppUser?
    @Published private(set) var deals: [Deal] = []
    @Published private(set) var tasks: [DailyTask] = []
    @Published private(set) var monthlyGoal = 15
    @Published private(set) var taskDate = DateOnly.string(Date())
    @Published private(set) var isLoading = false
    @Published private(set) var isMutating = false
    @Published var error: String?
    @Published private(set) var sessionState: SessionState = .restoring
    @Published private(set) var lastSynced: Date?
    @Published private(set) var isDemo = false

    private let api: DealAPI
    private var generation = 0
    private var taskRequest = 0
    private var dataRevision = 0
    private var demoTasks: [DailyTask] = []

    init(api: DealAPI? = nil) { self.api = api ?? APIClient() }

    func clearError() { error = nil }

    func bootstrap() async {
        guard !isDemo else { return }
        guard api.hasStoredSession else { sessionState = .signedOut; return }
        await refresh()
    }

    func refresh() async {
        guard !isLoading, !isMutating else { return }
        if isDemo { lastSynced = Date(); return }
        guard api.hasStoredSession else { clearUserState(); return }
        isLoading = true
        error = nil
        let version = generation
        defer { if version == generation { isLoading = false } }
        do {
            guard let signedInUser = try await api.currentUser() else { clearUserState(); return }
            guard version == generation else { return }
            user = signedInUser
            sessionState = .signedIn
            let newDeals = try await api.fetchDeals()
            let newGoal = try await api.fetchGoal()
            let requestedDate = taskDate
            let newTasks = try await api.fetchTasks(date: requestedDate)
            guard version == generation else { return }
            deals = newDeals.sorted(by: DealQueries.sortDeals)
            monthlyGoal = newGoal
            if requestedDate == taskDate { tasks = sortTasks(newTasks) }
            lastSynced = Date()
        } catch {
            guard version == generation else { return }
            handle(error)
        }
    }

    func login(email: String, password: String) async -> Bool {
        await authenticate { try await self.api.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password) }
    }

    func register(name: String, email: String, password: String) async -> Bool {
        await authenticate { try await self.api.register(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password) }
    }

    private func authenticate(_ action: () async throws -> AppUser) async -> Bool {
        guard !isMutating else { return false }
        generation += 1
        let version = generation
        isMutating = true
        isLoading = false
        error = nil
        do {
            let signedInUser = try await action()
            guard version == generation else { return false }
            isDemo = false
            user = signedInUser
            sessionState = .signedIn
            deals = []; tasks = []; demoTasks = []; monthlyGoal = 15; lastSynced = nil
            taskDate = DateOnly.string(Date())
            isMutating = false
            await refresh()
            return sessionState == .signedIn
        } catch {
            guard version == generation else { return false }
            isMutating = false
            sessionState = .signedOut
            handle(error)
            return false
        }
    }

    func saveDeal(_ deal: Deal, isNew: Bool) async -> Bool {
        let succeeded = await mutate { version in
            var updated = try deal.validated()
            if self.isDemo { updated.updatedAt = ISO8601DateFormatter().string(from: Date()) }
            else if let version = try await self.api.saveDeal(updated, isNew: isNew) { updated.updatedAt = version }
            guard self.generation == version else { throw CancellationError() }
            self.upsert(updated)
        }
        if succeeded, !isDemo { await refreshDealsAfterSave() }
        return succeeded
    }

    func toggleChecklist(dealID: String, item: ChecklistItem) async -> Bool {
        guard var deal = deals.first(where: { $0.id == dealID }) else { return false }
        deal.set(item, to: !deal.value(for: item))
        return await saveDeal(deal, isNew: false)
    }

    func deleteDeal(_ deal: Deal) async -> Bool {
        await mutate { version in
            if !self.isDemo { try await self.api.deleteDeal(id: deal.id) }
            guard self.generation == version else { throw CancellationError() }
            self.deals.removeAll { $0.id == deal.id }
        }
    }

    func loadTasks(for date: String) async {
        guard DateOnly.parse(date) != nil else { return }
        let dateChanged = taskDate != date
        taskDate = date
        taskRequest += 1
        let request = taskRequest
        let version = generation
        let revision = dataRevision
        if isDemo { tasks = sortTasks(demoTasks.filter { $0.taskDate == date }); return }
        guard sessionState == .signedIn else { return }
        // A different day's tasks must never appear under the new selected date.
        if dateChanged { tasks = [] }
        do {
            let loaded = try await api.fetchTasks(date: date)
            guard version == generation, request == taskRequest, taskDate == date, revision == dataRevision else { return }
            tasks = sortTasks(loaded)
        } catch {
            guard version == generation, request == taskRequest else { return }
            handle(error)
        }
    }

    func addTask(text: String, date: String) async -> Bool {
        await mutate { version in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 240, DateOnly.parse(date) != nil else {
                throw APIError.validation("Enter a task of up to 240 characters and choose a valid date.")
            }
            let task = DailyTask(taskDate: date, text: text, position: self.tasks.count)
            let created: DailyTask
            if self.isDemo { created = task; self.demoTasks.append(task) }
            else { created = try await self.api.createTask(task) }
            guard self.generation == version else { throw CancellationError() }
            if self.taskDate == date { self.tasks = self.sortTasks(self.tasks + [created]) }
        }
    }

    func toggleTask(_ task: DailyTask) async -> Bool {
        await mutate { version in
            var updated = task
            updated.completed.toggle()
            if !self.isDemo { try await self.api.updateTask(updated) }
            guard self.generation == version else { throw CancellationError() }
            self.tasks = self.sortTasks(self.tasks.map { $0.id == updated.id ? updated : $0 })
            if self.isDemo { self.demoTasks = self.demoTasks.map { $0.id == updated.id ? updated : $0 } }
        }
    }

    func deleteTask(_ task: DailyTask) async -> Bool {
        await mutate { version in
            if !self.isDemo { try await self.api.deleteTask(id: task.id) }
            guard self.generation == version else { throw CancellationError() }
            self.tasks.removeAll { $0.id == task.id }
            if self.isDemo { self.demoTasks.removeAll { $0.id == task.id } }
        }
    }

    func saveGoal(_ goal: Int) async -> Bool {
        await mutate { version in
            guard (1...100).contains(goal) else { throw APIError.validation("Choose a monthly goal from 1 to 100.") }
            if !self.isDemo { try await self.api.saveGoal(goal) }
            guard self.generation == version else { throw CancellationError() }
            self.monthlyGoal = goal
        }
    }

    func deleteAccount(password: String) async -> Bool {
        guard !isDemo else {
            error = "Demo accounts contain only sample data. Leave demo mode to manage your real account."
            return false
        }
        let succeeded = await mutate { _ in
            guard !password.isEmpty else { throw APIError.validation("Enter your password to confirm account deletion.") }
            try await self.api.deleteAccount(password: password)
        }
        if succeeded { clearUserState() }
        return succeeded
    }

    func logout() async {
        let wasDemo = isDemo
        // Clear visible data immediately, even when the network is unavailable.
        clearUserState()
        let version = generation
        if !wasDemo { try? await api.logout() }
        if version == generation { api.clearSession() }
    }

    func enterDemo() {
        generation += 1
        api.clearSession()
        isDemo = true
        isLoading = false
        isMutating = false
        error = nil
        user = AppUser(id: "demo-user", email: "demo@example.com", name: "Alex", isAdmin: false)
        sessionState = .signedIn
        monthlyGoal = 15
        taskDate = DateOnly.string(Date())
        deals = DemoData.deals(now: Date())
        demoTasks = [
            DailyTask(id: "demo-task-1", taskDate: taskDate, text: "Confirm today's delivery", position: 0),
            DailyTask(id: "demo-task-2", taskDate: taskDate, text: "Check registration with the office", position: 1),
            DailyTask(id: "demo-task-3", taskDate: taskDate, text: "Send a thank-you to yesterday's customers", completed: true, position: 2)
        ]
        tasks = sortTasks(demoTasks)
        lastSynced = nil
    }

    private func mutate(_ action: (Int) async throws -> Void) async -> Bool {
        guard !isMutating, sessionState == .signedIn else { return false }
        guard !isLoading else { error = "Please wait for your deals to finish refreshing."; return false }
        dataRevision += 1
        isMutating = true
        error = nil
        let version = generation
        defer { if version == generation { isMutating = false } }
        do {
            try await action(version)
            guard version == generation else { return false }
            if !isDemo { lastSynced = Date() }
            return true
        } catch {
            guard version == generation else { return false }
            if let apiError = error as? APIError, apiError.isConflict {
                if let latest = try? await api.fetchDeals(), version == generation { deals = latest.sorted(by: DealQueries.sortDeals) }
            }
            guard version == generation else { return false }
            handle(error, writing: true)
            return false
        }
    }

    private func refreshDealsAfterSave() async {
        let version = generation
        let revision = dataRevision
        do {
            let latest = try await api.fetchDeals()
            guard version == generation, revision == dataRevision else { return }
            deals = latest.sorted(by: DealQueries.sortDeals)
            lastSynced = Date()
        } catch {
            guard version == generation else { return }
            if error as? APIError == .unauthorized { handle(error) }
            else { self.error = "Your deal was saved. The latest server view could not be refreshed; pull to refresh when connected." }
        }
    }

    private func upsert(_ deal: Deal) {
        if let index = deals.firstIndex(where: { $0.id == deal.id }) { deals[index] = deal }
        else { deals.append(deal) }
        deals.sort(by: DealQueries.sortDeals)
    }

    private func sortTasks(_ tasks: [DailyTask]) -> [DailyTask] {
        tasks.sorted {
            if $0.completed != $1.completed { return !$0.completed }
            if $0.position != $1.position { return $0.position < $1.position }
            return $0.createdAt < $1.createdAt
        }
    }

    private func handle(_ caught: Error, writing: Bool = false) {
        if caught is CancellationError { return }
        if caught as? APIError == .unauthorized { api.clearSession(); clearUserState() }
        if let network = caught as? URLError {
            if network.code == .cancelled { return }
            error = writing
                ? "Couldn't confirm your changes were saved. Check your connection and refresh before retrying."
                : "Couldn't connect to ezDealTrack. Check your connection and try again."
        } else { error = caught.localizedDescription }
    }

    private func clearUserState() {
        generation += 1
        taskRequest += 1
        user = nil; deals = []; tasks = []; demoTasks = []; monthlyGoal = 15
        lastSynced = nil; isLoading = false; isMutating = false; isDemo = false
        sessionState = .signedOut
        error = nil
    }
}

enum DemoData {
    static func deals(now: Date) -> [Deal] {
        let calendar = DateOnly.calendar()
        let today = DateOnly.string(now)
        let month = DateOnly.month(now)
        let day = calendar.component(.day, from: now)
        var deals = (0..<12).map { index in
            Deal(id: "demo-paid-\(index)", saleDate: month + String(format: "-%02d", 1 + index % max(day, 1)),
                 stockNumber: "A\(4_100 + index)", vehicleType: index.isMultiple(of: 3) ? "Pre-Owned" : "New",
                 customerName: ["Taylor Morgan", "Jordan Brooks", "Casey Rivera", "Avery Parker"][index % 4],
                 insurance: true, gas: true, registration: true, inspectionSticker: true, detail: true,
                 delivered: true, paid: true, deliveryDate: today, status: "Delivered", notes: "Sample deal for the app demo.")
        }
        deals.append(Deal(id: "demo-delivery", saleDate: today, stockNumber: "M4281", customerName: "Jamie Bennett",
                          insurance: true, gas: true, registration: false, inspectionSticker: true, detail: false,
                          deliveryDate: today, notes: "Confirm registration and detail before delivery."))
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        deals.append(Deal(id: "demo-upcoming", saleDate: today, stockNumber: "M4310", vehicleType: "Pre-Owned",
                          customerName: "Riley Thompson", insurance: true, registration: true,
                          deliveryDate: DateOnly.string(tomorrow), notes: "Delivery scheduled for tomorrow."))
        let previous = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        deals.append(Deal(id: "demo-carryover", saleDate: DateOnly.string(previous), stockNumber: "M3902",
                          customerName: "Sam Ellis", insurance: true, gas: true, registration: false,
                          inspectionSticker: true, detail: true, deliveryDate: today,
                          status: "Issue / Needs Attention", notes: "Follow up on registration. Sample carryover deal."))
        return deals.sorted(by: DealQueries.sortDeals)
    }
}
