import Foundation
import UserNotifications

/// At most one message a day, nothing from 11 PM to 8 AM, and only the agent's discreet text.
@MainActor final class Notifier {
    static let id = "companion.plan"
    private let defaults = UserDefaults.standard
    /// A bare Mac preview has no bundle, and the system refuses it notifications.
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
    private var asking: Task<Void, Never>?

    func askPermission() {
        guard let center else { return }
        asking = Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    /// Asks, and waits for the answer.
    func ask() async { askPermission(); await asking?.value }

    func schedule(_ plan: Plan, demoAfter: Double?) {
        guard let center else { return }
        let last = defaults.object(forKey: "lastNotification") as? Date
        guard let fire = Self.fireDate(plan.notifyAt, now: Date(), last: last, demoAfter: demoAfter) else { return cancel() }
        defaults.set(fire, forKey: "lastNotification")
        let content = UNMutableNotificationContent()
        content.title = "Companion"
        content.body = plan.notification
        content.sound = .default
        content.userInfo = ["open": Stage.plan.rawValue]
        let asking = asking
        Task {
            await asking?.value
            // Counted from now, after any permission question was answered.
            let wait = max(1, demoAfter ?? fire.timeIntervalSinceNow)
            try? await center.add(UNNotificationRequest(identifier: Self.id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
        }
    }

    /// When to show it, or nil when the rules say to stay quiet.
    nonisolated static func fireDate(_ wanted: Date, now: Date, last: Date?, demoAfter: Double?) -> Date? {
        if let demoAfter { return now.addingTimeInterval(max(1, demoAfter)) }
        let c = Week.calendar
        // A few hours late is still useful; a day late is not.
        guard wanted > now.addingTimeInterval(-6 * 3600) else { return nil }
        let fire = max(wanted, now.addingTimeInterval(5))
        guard (8 ..< 23).contains(c.component(.hour, from: fire)) else { return nil }
        if let last, last <= now, c.isDate(last, inSameDayAs: fire) { return nil }
        return fire
    }

    /// Also takes back what is already on the lock screen.
    func clear() {
        cancel()
        center?.removeAllPendingNotificationRequests()
        center?.removeAllDeliveredNotifications()
        defaults.removeObject(forKey: "lastNotification")
    }
    func cancel() {
        center?.removePendingNotificationRequests(withIdentifiers: [Self.id])
        // One that never arrived doesn't use up its day.
        if let last = defaults.object(forKey: "lastNotification") as? Date, last > Date() { defaults.removeObject(forKey: "lastNotification") }
    }
}

/// Opens the plan when the notification is tapped, also when that starts the app.
final class NotificationTaps: NSObject, UNUserNotificationCenterDelegate {
    @MainActor static let shared = NotificationTaps()
    @MainActor weak var store: Store?

    @MainActor func listen(for store: Store) {
        self.store = store
        if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        Task { @MainActor in store?.openPlan(); done() }
    }
}
