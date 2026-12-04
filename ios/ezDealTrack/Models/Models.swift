import Foundation

struct AppUser: Codable, Equatable, Identifiable {
    let id: String
    var email: String
    var name: String?
    var isAdmin: Bool = false

    var firstName: String {
        let candidate = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return candidate.split(separator: " ").first.map(String.init) ?? "there"
    }
}

enum ChecklistItem: String, CaseIterable, Identifiable, Codable {
    case insurance, gas, registration, inspectionSticker, detail, delivered, paid
    var id: String { rawValue }
    var title: String {
        switch self {
        case .insurance: return "Insurance"
        case .gas: return "Gas"
        case .registration: return "Registration"
        case .inspectionSticker: return "Inspection sticker"
        case .detail: return "Detail"
        case .delivered: return "Delivered"
        case .paid: return "Paid"
        }
    }
    var symbolName: String {
        switch self {
        case .insurance: return "checkmark.shield"
        case .gas: return "fuelpump"
        case .registration: return "doc.text"
        case .inspectionSticker: return "checkmark.seal"
        case .detail: return "sparkles"
        case .delivered: return "car.side"
        case .paid: return "checkmark.circle"
        }
    }
}

struct Deal: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var saleDate: String = DateOnly.string(Date())
    var stockNumber: String = ""
    var vehicleType: String = "New"
    var customerName: String = ""
    var insurance: Bool = false
    var gas: Bool = false
    var registration: Bool = false
    var inspectionSticker: Bool = false
    var detail: Bool = false
    var delivered: Bool = false
    var paid: Bool = false
    var deliveryDate: String = ""
    var status: String = "Pending Delivery"
    var notes: String = ""
    var createdAt: String = ""
    var updatedAt: String = ""

    static let statuses = ["Pending Delivery", "Delivered", "Holding", "Issue / Needs Attention"]
    static let vehicleTypes = ["New", "Pre-Owned"]
    var isDelivered: Bool { delivered || status == "Delivered" }
    var missingItems: [ChecklistItem] { ChecklistItem.allCases.filter { !value(for: $0) } }
    var completedCount: Int { ChecklistItem.allCases.count - missingItems.count }
    var checklistProgress: Double { Double(completedCount) / Double(ChecklistItem.allCases.count) }
    var isComplete: Bool { missingItems.isEmpty }

    func value(for item: ChecklistItem) -> Bool {
        switch item {
        case .insurance: return insurance
        case .gas: return gas
        case .registration: return registration
        case .inspectionSticker: return inspectionSticker
        case .detail: return detail
        case .delivered: return isDelivered
        case .paid: return paid
        }
    }

    mutating func set(_ item: ChecklistItem, to value: Bool) {
        switch item {
        case .insurance: insurance = value
        case .gas: gas = value
        case .registration: registration = value
        case .inspectionSticker: inspectionSticker = value
        case .detail: detail = value
        case .delivered:
            delivered = value
            if value { status = "Delivered" }
            else if status == "Delivered" { status = "Pending Delivery" }
        case .paid: paid = value
        }
    }

    func validated() throws -> Deal {
        var result = self
        result.customerName = customerName.trimmingCharacters(in: .whitespacesAndNewlines)
        result.stockNumber = stockNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        result.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.customerName.isEmpty else { throw APIError.validation("Enter a customer name.") }
        guard result.customerName.count <= 120, result.stockNumber.count <= 40, result.notes.count <= 1_000 else {
            throw APIError.validation("Use up to 120 characters for a customer, 40 for stock, and 1,000 for notes.")
        }
        guard DateOnly.parse(saleDate) != nil, deliveryDate.isEmpty || DateOnly.parse(deliveryDate) != nil else {
            throw APIError.validation("Choose a valid sale date and delivery date.")
        }
        guard Self.statuses.contains(status), Self.vehicleTypes.contains(vehicleType) else {
            throw APIError.validation("Choose a valid deal status and vehicle type.")
        }
        if result.isDelivered { result.delivered = true; result.status = "Delivered" }
        return result
    }
}

struct DailyTask: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var taskDate: String = DateOnly.string(Date())
    var text: String
    var completed: Bool = false
    var position: Int = 0
    var createdAt: String = ""
    var updatedAt: String = ""

    enum CodingKeys: String, CodingKey { case id, taskDate, text, completed, position, createdAt, updatedAt }

    init(id: String = UUID().uuidString, taskDate: String = DateOnly.string(Date()), text: String,
         completed: Bool = false, position: Int = 0, createdAt: String = "", updatedAt: String = "") {
        self.id = id; self.taskDate = taskDate; self.text = text; self.completed = completed
        self.position = position; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        taskDate = try container.decode(String.self, forKey: .taskDate)
        text = try container.decode(String.self, forKey: .text)
        completed = try container.decode(Bool.self, forKey: .completed)
        position = try container.decodeIfPresent(Int.self, forKey: .position) ?? 0
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
    }
}

enum SessionState: Equatable { case restoring, signedOut, signedIn }

struct DealMetrics: Equatable {
    let sold: Int
    let delivered: Int
    let paid: Int
    let openItems: Int
    let goal: Int
    let progress: Double
    let projectedPaid: Double?
    let paceDelta: Double?
    let previousPending: Int
}

enum DateOnly {
    static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func string(_ date: Date, timeZone: TimeZone = .current) -> String {
        let parts = calendar(timeZone: timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func parse(_ value: String, timeZone: TimeZone = .current) -> Date? {
        guard value.count == 10 else { return nil }
        let components = value.split(separator: "-", omittingEmptySubsequences: false)
        guard components.count == 3, components[0].count == 4, components[1].count == 2,
              components[2].count == 2, let year = Int(components[0]), let month = Int(components[1]),
              let day = Int(components[2]), (1...9999).contains(year) else { return nil }
        let calendar = calendar(timeZone: timeZone)
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              string(date, timeZone: timeZone) == value else { return nil }
        return date
    }

    static func month(_ date: Date, timeZone: TimeZone = .current) -> String {
        String(string(date, timeZone: timeZone).prefix(7))
    }

    static func monthLabel(_ value: String) -> String {
        guard let date = parse(value + "-01") else { return value }
        let formatter = DateFormatter()
        formatter.calendar = calendar(); formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    static func display(_ value: String) -> String {
        guard let date = parse(value) else { return "Not scheduled" }
        let formatter = DateFormatter()
        formatter.calendar = calendar(); formatter.setLocalizedDateFormatFromTemplate("MMM d")
        return formatter.string(from: date)
    }
}

struct DailySales: Identifiable, Equatable {
    let date: Date
    let sold: Int
    var id: Date { date }
}

struct RollingSales {
    let days: [DailySales]
    // Calendar weekday numbers: Sunday = 1. Keep every tied winner.
    let strongestWeekdays: [Int]
    let strongestWeekdaySales: Int
    var total: Int { days.reduce(0) { $0 + $1.sold } }
    var dailyAverage: Double { Double(total) / 30 }
}

enum DealQueries {
    static func rollingSales(deals: [Deal], now: Date = Date(), timeZone: TimeZone = .current) -> RollingSales {
        let calendar = DateOnly.calendar(timeZone: timeZone)
        let today = calendar.startOfDay(for: now)
        let counts = Dictionary(grouping: deals, by: \.saleDate).mapValues(\.count)
        let days = (-29...0).compactMap { offset -> DailySales? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return DailySales(date: date, sold: counts[DateOnly.string(date, timeZone: timeZone), default: 0])
        }
        var weekdays = Array(repeating: 0, count: 8)
        for day in days { weekdays[calendar.component(.weekday, from: day.date)] += day.sold }
        let best = weekdays.max() ?? 0
        return RollingSales(days: days, strongestWeekdays: best == 0 ? [] : (1...7).filter { weekdays[$0] == best },
                            strongestWeekdaySales: best)
    }

    static func outstandingDeals(deals: [Deal]) -> [Deal] {
        deals.filter { !$0.isComplete }.sorted(by: sortDeals)
    }

    static func selectedMonth(deals: [Deal], month: String) -> [Deal] {
        deals.filter { String($0.saleDate.prefix(7)) == month }.sorted(by: sortDeals)
    }

    static func previousPending(deals: [Deal], month: String, now: Date = Date()) -> [Deal] {
        let current = DateOnly.month(now)
        guard month == current else { return [] }
        return deals.filter { !$0.saleDate.isEmpty && String($0.saleDate.prefix(7)) < current && !$0.isDelivered }.sorted(by: sortDeals)
    }

    static func search(deals: [Deal], query: String) -> [Deal] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return deals.sorted(by: sortDeals) }
        return deals.filter {
            [$0.customerName, $0.stockNumber, $0.notes, $0.vehicleType, $0.status, $0.saleDate, $0.deliveryDate]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }.sorted(by: sortDeals)
    }

    static func upcoming(deals: [Deal], from: Date = Date(), days: Int = 7) -> [Deal] {
        let today = DateOnly.string(from)
        let endDate = DateOnly.calendar().date(byAdding: .day, value: max(0, days), to: from) ?? from
        let end = DateOnly.string(endDate)
        return deals.filter { !$0.isDelivered && !$0.deliveryDate.isEmpty && $0.deliveryDate >= today && $0.deliveryDate <= end }
            .sorted { $0.deliveryDate == $1.deliveryDate ? $0.customerName < $1.customerName : $0.deliveryDate < $1.deliveryDate }
    }

    static func metrics(deals: [Deal], month: String, goal: Int, now: Date = Date()) -> DealMetrics {
        let selected = selectedMonth(deals: deals, month: month)
        let paid = selected.filter(\.paid).count
        let goal = max(1, goal)
        let calendar = DateOnly.calendar()
        let day = calendar.component(.day, from: now)
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let isCurrent = month == DateOnly.month(now)
        return DealMetrics(sold: selected.count, delivered: selected.filter(\.isDelivered).count, paid: paid,
                           openItems: selected.reduce(0) { $0 + $1.missingItems.count }, goal: goal,
                           progress: min(Double(paid) / Double(goal), 1),
                           projectedPaid: isCurrent ? Double(paid) / Double(day) * Double(days) : nil,
                           paceDelta: isCurrent ? Double(paid) - Double(goal) * Double(day) / Double(days) : nil,
                           previousPending: previousPending(deals: deals, month: month, now: now).count)
    }

    static func sortDeals(_ first: Deal, _ second: Deal) -> Bool {
        first.saleDate == second.saleDate ? first.createdAt > second.createdAt : first.saleDate > second.saleDate
    }
}
