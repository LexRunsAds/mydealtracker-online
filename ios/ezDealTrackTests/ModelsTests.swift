import XCTest
@testable import ezDealTrack

final class ModelsTests: XCTestCase {
    func testLiveDealResponseUsesCamelCaseAndAllChecklistFields() throws {
        let data = Data(#"{"deals":[{"id":"record-1","saleDate":"2026-11-30","stockNumber":"M4210","vehicleType":"Pre-Owned","customerName":"Sample Customer","insurance":true,"gas":false,"registration":true,"inspectionSticker":true,"detail":false,"delivered":false,"paid":true,"deliveryDate":"2026-12-01","status":"Pending Delivery","notes":"Sample only","createdAt":"2026-11-30 12:00:00","updatedAt":"2026-11-30T12:00:00.000Z"}]}"#.utf8)
        let response = try JSONDecoder().decode(DealsResponse.self, from: data)
        let deal = try XCTUnwrap(response.deals.first)
        XCTAssertEqual(deal.stockNumber, "M4210")
        XCTAssertTrue(deal.inspectionSticker)
        XCTAssertTrue(deal.paid)
        XCTAssertEqual(deal.missingItems, [.gas, .detail, .delivered])
        XCTAssertEqual(deal.completedCount, 4)
    }

    func testCreatedTaskResponseDoesNotRequireReadOnlyTimestamps() throws {
        let data = Data(#"{"id":"task-1","taskDate":"2026-11-30","text":"Confirm a delivery","completed":false,"position":0}"#.utf8)
        let task = try JSONDecoder().decode(DailyTask.self, from: data)
        XCTAssertEqual(task.text, "Confirm a delivery")
        XCTAssertEqual(task.updatedAt, "")
    }

    func testPaidGoalMatchesWebsiteEvenWhenDeliveryIsNotChecked() throws {
        let now = try XCTUnwrap(DateOnly.parse("2026-11-15"))
        let deals = [
            Deal(id: "paid", saleDate: "2026-11-01", customerName: "One", paid: true),
            Deal(id: "delivered", saleDate: "2026-11-02", customerName: "Two", delivered: true, status: "Delivered"),
            Deal(id: "old", saleDate: "2026-10-30", customerName: "Three", paid: true)
        ]
        let metrics = DealQueries.metrics(deals: deals, month: "2026-11", goal: 15, now: now)
        XCTAssertEqual(metrics.sold, 2)
        XCTAssertEqual(metrics.delivered, 1)
        XCTAssertEqual(metrics.paid, 1)
        XCTAssertEqual(metrics.progress, 1.0 / 15.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.projectedPaid, 2)
        XCTAssertEqual(metrics.previousPending, 1)
    }

    func testPriorPendingIsOnlyShownForCurrentMonth() throws {
        let now = try XCTUnwrap(DateOnly.parse("2026-12-01"))
        let deals = [
            Deal(id: "pending", saleDate: "2026-11-30", customerName: "One"),
            Deal(id: "delivered-status", saleDate: "2026-11-29", customerName: "Two", status: "Delivered"),
            Deal(id: "current", saleDate: "2026-12-01", customerName: "Three")
        ]
        XCTAssertEqual(DealQueries.previousPending(deals: deals, month: "2026-12", now: now).map(\.id), ["pending"])
        XCTAssertTrue(DealQueries.previousPending(deals: deals, month: "2026-11", now: now).isEmpty)
    }

    func testGlobalSearchFindsStockAcrossEveryMonth() {
        let deals = [
            Deal(id: "old-stock", saleDate: "2025-02-12", stockNumber: "M4001", customerName: "One"),
            Deal(id: "other", saleDate: "2026-11-01", stockNumber: "M4100", customerName: "Two")
        ]
        XCTAssertEqual(DealQueries.search(deals: deals, query: " m4001 ").map(\.id), ["old-stock"])
    }

    func testDateKeysFollowLocalDayAndMonthAcrossUTCMidnight() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-01T02:00:00Z"))
        let eastern = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        XCTAssertEqual(DateOnly.string(date, timeZone: eastern), "2026-11-30")
        XCTAssertEqual(DateOnly.month(date, timeZone: eastern), "2026-11")
    }

    func testDateParserRejectsImpossibleDaysAndAcceptsLeapDay() {
        XCTAssertNotNil(DateOnly.parse("2028-02-29"))
        XCTAssertNil(DateOnly.parse("2026-02-29"))
        XCTAssertNil(DateOnly.parse("2026-11-31"))
        XCTAssertNil(DateOnly.parse("2026-13-01"))
        XCTAssertNil(DateOnly.parse("26-1-1"))
    }

    func testHistoricalMonthDoesNotUseCurrentMonthPace() throws {
        let now = try XCTUnwrap(DateOnly.parse("2026-12-01"))
        let metrics = DealQueries.metrics(deals: [], month: "2026-11", goal: 15, now: now)
        XCTAssertNil(metrics.paceDelta)
        XCTAssertNil(metrics.projectedPaid)
    }

    func testReopeningDeliveryAlsoClearsDeliveredStatus() {
        var deal = Deal(customerName: "Sample", delivered: true, status: "Delivered")
        deal.set(.delivered, to: false)
        XCTAssertFalse(deal.isDelivered)
        XCTAssertEqual(deal.status, "Pending Delivery")
    }

    func testUpcomingDeliveriesExcludeCompletedAndOverdue() throws {
        let now = try XCTUnwrap(DateOnly.parse("2026-11-30"))
        let deals = [
            Deal(id: "today", customerName: "One", deliveryDate: "2026-11-30"),
            Deal(id: "tomorrow", customerName: "Two", deliveryDate: "2026-12-01"),
            Deal(id: "yesterday", customerName: "Three", deliveryDate: "2026-11-29"),
            Deal(id: "done", customerName: "Four", delivered: true, deliveryDate: "2026-12-01")
        ]
        XCTAssertEqual(DealQueries.upcoming(deals: deals, from: now, days: 7).map(\.id), ["today", "tomorrow"])
    }
}
