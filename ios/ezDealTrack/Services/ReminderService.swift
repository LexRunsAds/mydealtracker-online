import Foundation
import UserNotifications

enum ReminderService {
    static func schedule(userID: String, dealID: String, date: Date) async throws {
        guard date > Date() else { throw ReminderError.pastDate }
        let center = UNUserNotificationCenter.current()
        let allowed = try await center.requestAuthorization(options: [.alert, .sound])
        guard allowed else { throw ReminderError.notAllowed }
        let content = UNMutableNotificationContent()
        content.title = "Your next delivery"
        content.body = "Take a moment to check the remaining steps in ezDealTrack."
        content.sound = .default
        // Customer names, stock numbers, and notes never appear on the lock screen.
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier(userID: userID, dealID: dealID), content: content, trigger: trigger)
        try await center.add(request)
    }

    static func remove(userID: String, dealID: String) {
        let id = identifier(userID: userID, dealID: dealID)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }

    static func clearAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    static func removeObsolete(userID: String, activeDealIDs: Set<String>) {
        let allowed = Set(activeDealIDs.map { identifier(userID: userID, dealID: $0) })
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let obsolete = requests.map(\.identifier).filter { $0.hasPrefix("ezdealtrack.") && !allowed.contains($0) }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: obsolete)
        }
    }

    private static func identifier(userID: String, dealID: String) -> String { "ezdealtrack.\(userID).\(dealID)" }

    enum ReminderError: LocalizedError {
        case pastDate, notAllowed
        var errorDescription: String? {
            switch self {
            case .pastDate: return "Choose a reminder time in the future."
            case .notAllowed: return "Notifications are turned off. Enable them for ezDealTrack in iPhone Settings to receive reminders."
            }
        }
    }
}
