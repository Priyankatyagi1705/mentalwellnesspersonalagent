import Foundation
import UserNotifications

/// Stays close around a hard evening: ideas when they are ready, a nudge before each thing they chose, a check-in after.
/// Nothing from 11 PM to 8 AM, never two close together, and only discreet text: no names, no feelings.
@MainActor final class Notifier {
    static let id = "companion.plan"
    private static let momentIds = (0 ..< 6).map { "companion.moment.\($0)" }
    /// Goes up whenever the moments change, so a slower, older request can't add itself back.
    private var round = 0
    private let defaults = UserDefaults.standard
    /// A bare Mac preview has no bundle, and the system refuses it notifications.
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
    private var asking: Task<Void, Never>?

    func askPermission() {
        guard let center else { return }
        asking = Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    /// Right now, because signs lined up. The app decided that on its own, so the words say nothing about why.
    func reachOut() {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = "Companion"
        content.body = Notice.lockScreen
        content.sound = .default
        content.userInfo = ["open": Stage.home.rawValue]
        center.add(UNNotificationRequest(identifier: "companion.notice", content: content, trigger: nil))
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

    /// One message on the lock screen, and the screen it opens.
    struct Moment: Equatable { var at: Date; var text: String; var open: Stage }

    /// Before each thing they chose, and once after the last. Never for something a friend hasn't said yes to.
    nonisolated static func moments(_ plan: Plan, picked: Set<String>, now: Date) -> [Moment] {
        let chosen = plan.items.filter { picked.contains($0.id) && ["ready", "confirmed"].contains($0.status ?? "ready") }.sorted { $0.at < $1.at }
        guard let last = chosen.last else { return [] }
        let c = Week.calendar
        var all = chosen.map { Moment(at: $0.at.addingTimeInterval(-30 * 60), text: "Coming up soon, if you still feel like it.", open: .plan) }
        // Two hours after the last thing, or 10:30 PM if that comes first.
        let latest = c.date(bySettingHour: 22, minute: 30, second: 0, of: last.at) ?? last.at
        all.append(Moment(at: max(last.at, min(last.at.addingTimeInterval(2 * 3600), latest)), text: "I'm here if you want to talk.", open: .checkin))
        var kept: [Moment] = []
        for m in all where m.at > now && (8 ..< 23).contains(c.component(.hour, from: m.at)) {
            if let before = kept.last, m.at.timeIntervalSince(before.at) < 45 * 60 {
                if m.open == .checkin { kept.removeLast() } else { continue }      // the check-in matters more
            }
            kept.append(m)
        }
        return Array(kept.suffix(momentLimit))
    }
    nonisolated static let momentLimit = 6

    /// Replaces the moments around the evening with the ones that fit what they chose.
    func follow(_ plan: Plan, picked: Set<String>) {
        cancelMoments()
        guard let center else { return }
        let moments = Self.moments(plan, picked: picked, now: Date()), mine = round, asking = asking
        Task {
            await asking?.value
            for (id, m) in zip(Self.momentIds, moments) {
                guard round == mine else { return }
                let content = UNMutableNotificationContent()
                content.title = "Companion"
                content.body = m.text
                content.sound = .default
                content.userInfo = ["open": m.open.rawValue]
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, m.at.timeIntervalSinceNow), repeats: false)))
                // Changed while this one was being added: take it back.
                if round != mine { center.removePendingNotificationRequests(withIdentifiers: [id]); return }
            }
        }
    }
    func cancelMoments() {
        round += 1
        center?.removePendingNotificationRequests(withIdentifiers: Self.momentIds)
    }

    /// When to say ideas are ready, or nil when the rules say to stay quiet. That news comes once a day at most.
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
        cancelMoments()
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
        let open = response.notification.request.content.userInfo["open"] as? String
        Task { @MainActor in
            if open == Stage.checkin.rawValue { store?.openCheckin() } else if open == Stage.home.rawValue { store?.openNotice() } else { store?.openPlan() }
            done()
        }
    }
}
