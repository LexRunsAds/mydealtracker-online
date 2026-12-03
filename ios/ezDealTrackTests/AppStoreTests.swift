import XCTest
@testable import ezDealTrack

@MainActor
final class AppStoreTests: XCTestCase {
    func testNetworkFailureKeepsSignedInUserAndExistingDeals() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        api.fetchError = URLError(.notConnectedToInternet)
        await store.refresh()
        XCTAssertEqual(store.sessionState, .signedIn)
        XCTAssertEqual(store.deals.count, 1)
        XCTAssertNotNil(store.error)
        XCTAssertNotNil(store.user)
    }

    func testExpiredSessionClearsCustomerDataAndToken() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        api.fetchError = APIError.unauthorized
        await store.refresh()
        XCTAssertEqual(store.sessionState, .signedOut)
        XCTAssertNil(store.user)
        XCTAssertTrue(store.deals.isEmpty)
        XCTAssertTrue(store.tasks.isEmpty)
        XCTAssertFalse(api.hasStoredSession)
    }

    func testFailedWriteDoesNotChangeLocalDealOrClaimSuccess() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        api.writeError = URLError(.notConnectedToInternet)
        var draft = store.deals[0]
        draft.customerName = "Unsaved change"
        let result = await store.saveDeal(draft, isNew: false)
        XCTAssertFalse(result)
        XCTAssertEqual(store.deals[0].customerName, "Sample Customer")
        XCTAssertNotNil(store.error)
    }

    func testSuccessfulSaveThenRefreshFailureDoesNotInviteDuplicateRetry() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        api.fetchError = URLError(.timedOut)
        let draft = Deal(id: "new-record", customerName: "New Sample")
        let result = await store.saveDeal(draft, isNew: true)
        XCTAssertTrue(result)
        XCTAssertEqual(store.deals.filter { $0.id == "new-record" }.count, 1)
        XCTAssertEqual(store.deals.first { $0.id == "new-record" }?.updatedAt, "2026-11-30T15:00:00.001Z")
        XCTAssertTrue(store.error?.contains("was saved") == true)
    }

    func testConflictRefreshesServerRecordAndLeavesDraftUncommitted() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        var draft = store.deals[0]
        draft.customerName = "Local draft"
        api.deals[0].customerName = "Updated on website"
        api.writeError = APIError.server(409, "This deal changed on another device. Refresh and review your changes.")
        let result = await store.saveDeal(draft, isNew: false)
        XCTAssertFalse(result)
        XCTAssertEqual(draft.customerName, "Local draft")
        XCTAssertEqual(store.deals[0].customerName, "Updated on website")
        XCTAssertTrue(store.error?.contains("another device") == true)
    }

    func testLogoutClearsAccountEvenIfNetworkRevocationFails() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        api.logoutError = URLError(.notConnectedToInternet)
        await store.logout()
        XCTAssertNil(store.user)
        XCTAssertEqual(store.sessionState, .signedOut)
        XCTAssertTrue(store.deals.isEmpty)
        XCTAssertTrue(store.tasks.isEmpty)
        XCTAssertFalse(api.hasStoredSession)
    }

    func testWrongAccountDeletionPasswordPreservesAccount() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        await store.bootstrap()
        api.writeError = APIError.server(403, "Password is incorrect.")
        let deleted = await store.deleteAccount(password: "incorrect")
        XCTAssertFalse(deleted)
        XCTAssertEqual(store.sessionState, .signedIn)
        XCTAssertEqual(store.deals.count, 1)
    }

    func testDemoChangesNeverReachServer() async {
        let api = StubAPI()
        let store = AppStore(api: api)
        store.enterDemo()
        let result = await store.saveDeal(Deal(customerName: "Demo only"), isNew: true)
        let task = await store.addTask(text: "Local demo task", date: store.taskDate)
        let goal = await store.saveGoal(20)
        await store.refresh()
        XCTAssertTrue(result && task && goal)
        XCTAssertTrue(store.isDemo)
        XCTAssertEqual(api.networkCalls, 0)
    }

    func testColdRestoreNetworkFailureRetainsSessionForRetry() async {
        let api = StubAPI()
        api.userError = URLError(.notConnectedToInternet)
        let store = AppStore(api: api)
        await store.bootstrap()
        XCTAssertEqual(store.sessionState, .restoring)
        XCTAssertNotNil(store.error)
        XCTAssertFalse(store.isLoading)
        XCTAssertTrue(api.hasStoredSession)
        api.userError = nil
        await store.bootstrap()
        XCTAssertEqual(store.sessionState, .signedIn)
    }
}

@MainActor
private final class StubAPI: DealAPI {
    var hasStoredSession = true
    var networkCalls = 0
    var fetchError: Error?
    var writeError: Error?
    var logoutError: Error?
    var userError: Error?
    var deals = [Deal(id: "sample-1", customerName: "Sample Customer", updatedAt: "2026-11-30T12:00:00.000Z")]
    let user = AppUser(id: "user-1", email: "sample@example.com", name: "Sample", isAdmin: false)

    func currentUser() async throws -> AppUser? { networkCalls += 1; if let userError { throw userError }; return user }
    func login(email: String, password: String) async throws -> AppUser { networkCalls += 1; hasStoredSession = true; return user }
    func register(name: String, email: String, password: String) async throws -> AppUser { try await login(email: email, password: password) }
    func fetchDeals() async throws -> [Deal] { networkCalls += 1; if let fetchError { throw fetchError }; return deals }
    func saveDeal(_ deal: Deal, isNew: Bool) async throws -> String? {
        networkCalls += 1
        if let writeError { throw writeError }
        deals.removeAll { $0.id == deal.id }; deals.append(deal)
        return "2026-11-30T15:00:00.001Z"
    }
    func deleteDeal(id: String) async throws { networkCalls += 1; if let writeError { throw writeError }; deals.removeAll { $0.id == id } }
    func fetchTasks(date: String) async throws -> [DailyTask] { networkCalls += 1; return [DailyTask(id: "task-1", taskDate: date, text: "Sample task")] }
    func createTask(_ task: DailyTask) async throws -> DailyTask { networkCalls += 1; if let writeError { throw writeError }; return task }
    func updateTask(_ task: DailyTask) async throws { networkCalls += 1; if let writeError { throw writeError } }
    func deleteTask(id: String) async throws { networkCalls += 1; if let writeError { throw writeError } }
    func fetchGoal() async throws -> Int { networkCalls += 1; return 15 }
    func saveGoal(_ goal: Int) async throws { networkCalls += 1; if let writeError { throw writeError } }
    func deleteAccount(password: String) async throws { networkCalls += 1; if let writeError { throw writeError }; clearSession() }
    func logout() async throws { networkCalls += 1; if let logoutError { throw logoutError }; clearSession() }
    func clearSession() { hasStoredSession = false }
}
