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
    func testRollingSalesIncludesThirtyDaysAcrossYearBoundaryAndZeroDays() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(DateOnly.parse("2027-01-02", timeZone: zone))
        let deals = [
            Deal(saleDate: "2026-12-03"), // outside the inclusive window
            Deal(saleDate: "2026-12-04"),
            Deal(saleDate: "2027-01-02"), Deal(saleDate: "2027-01-02"),
            Deal(saleDate: "2027-01-03"), Deal(saleDate: "invalid")
        ]
        let sales = DealQueries.rollingSales(deals: deals, now: now, timeZone: zone)
        XCTAssertEqual(sales.days.count, 30)
        XCTAssertEqual(DateOnly.string(try XCTUnwrap(sales.days.first).date, timeZone: zone), "2026-12-04")
        XCTAssertEqual(sales.days.first?.sold, 1)
        XCTAssertEqual(sales.days.last?.sold, 2)
        XCTAssertEqual(sales.days.filter { $0.sold == 0 }.count, 28)
        XCTAssertEqual(sales.total, 3)
        XCTAssertEqual(sales.dailyAverage, 0.1, accuracy: 0.0001)
        XCTAssertEqual(sales.strongestWeekdays, [7])
        XCTAssertEqual(sales.strongestWeekdaySales, 2)
    }

    func testRollingSalesNoSalesHasNoWinningWeekday() throws {
        let sales = DealQueries.rollingSales(deals: [], now: try XCTUnwrap(DateOnly.parse("2026-12-01")))
        XCTAssertEqual(sales.days.count, 30)
        XCTAssertEqual(sales.total, 0)
        XCTAssertEqual(sales.dailyAverage, 0)
        XCTAssertTrue(sales.strongestWeekdays.isEmpty)
    }

    func testRollingSalesAggregatesWeekdaysAndPreservesTies() throws {
        let deals = [Deal(saleDate: "2026-11-23"), Deal(saleDate: "2026-11-30"),
                     Deal(saleDate: "2026-11-24"), Deal(saleDate: "2026-12-01")]
        let sales = DealQueries.rollingSales(deals: deals, now: try XCTUnwrap(DateOnly.parse("2026-12-01")))
        XCTAssertEqual(sales.strongestWeekdays, [2, 3])
        XCTAssertEqual(sales.strongestWeekdaySales, 2)
    }

    func testRollingSalesUsesLocalCalendarAcrossDaylightSaving() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-02T02:00:00Z"))
        let sales = DealQueries.rollingSales(deals: [Deal(saleDate: "2026-11-01"), Deal(saleDate: "2026-11-02")], now: now, timeZone: zone)
        XCTAssertEqual(sales.days.count, 30)
        XCTAssertEqual(Set(sales.days.map { DateOnly.string($0.date, timeZone: zone) }).count, 30)
        XCTAssertEqual(DateOnly.string(try XCTUnwrap(sales.days.last).date, timeZone: zone), "2026-11-01")
        XCTAssertEqual(sales.total, 1)
    }

    func testOutstandingAgendaKeepsPaidDeliveredAndUndatedDealsUntilChecklistComplete() {
        var paid = Deal(id: "paid", saleDate: "2025-01-01", insurance: true, registration: true,
                        delivered: true, paid: true, status: "Delivered")
        let unpaid = Deal(id: "unpaid", saleDate: "2026-12-01")
        XCTAssertEqual(paid.missingItems, [.gas, .inspectionSticker, .detail])
        XCTAssertEqual(Set(DealQueries.outstandingDeals(deals: [paid, unpaid]).map(\.id)), ["paid", "unpaid"])
        paid.gas = true; paid.inspectionSticker = true; paid.detail = true
        XCTAssertEqual(DealQueries.outstandingDeals(deals: [paid, unpaid]).map(\.id), ["unpaid"])
    }

}
