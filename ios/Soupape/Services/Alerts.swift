import SwiftData
import UserNotifications

/// Notifications locales pour les échéances datées. On reprogramme tout à chaque changement.
@MainActor
enum Alerts {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func refresh(_ context: ModelContext) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard UserDefaults.standard.bool(forKey: SettingsKey.alerts) else { return }

        for r in (try? context.fetch(FetchDescriptor<ServiceReminder>())) ?? [] {
            guard let next = ReminderDue(r.record, odometer: nil, now: .now).nextDate else { continue }
            schedule("reminder-" + r.uid, r.title, date: next, daysBefore: [14, 0])
        }
        for d in (try? context.fetch(FetchDescriptor<VehicleDocument>())) ?? [] {
            if let date = d.expiryDate { schedule("document-" + d.uid, "\(d.title) : expiration", date: date, daysBefore: [30, 7]) }
        }
        let payments = (try? context.fetch(FetchDescriptor<InsurancePayment>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        if let p = payments.first(where: { $0.renewalDate != nil }), let date = p.renewalDate {
            schedule("insurance", "Assurance : renouvellement", date: date, daysBefore: [30, 7])
        }
    }

    private static func schedule(_ id: String, _ title: String, date: Date, daysBefore: [Int]) {
        for days in daysBefore {
            guard let day = Calendar.current.date(byAdding: .day, value: -days, to: date),
                  let fire = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = days == 0 ? "C'est aujourd'hui." : "Dans \(days) jours, le \(Fmt.date(date))."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(id)-\(days)", content: content, trigger: trigger))
        }
    }
}
