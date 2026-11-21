import Foundation
import UserNotifications

/// Local notifications. FocusFlow cannot run its model once iOS suspends it, so when the student
/// leaves mid-session it schedules ONE gentle refocus notification for later and cancels it on return.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    static let refocusID = "ff.refocus"
    static let breakOverID = "ff.breakover"

    /// Set by the engine. Called with the notification identifier when the student taps one.
    var onOpen: ((String) -> Void)?
    private let center = UNUserNotificationCenter.current()

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func schedule(id: String, title: String, body: String, after seconds: TimeInterval) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        c.interruptionLevel = .active
        let t = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: t))
    }

    func cancel(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func wasDelivered(_ id: String) async -> Bool {
        await center.deliveredNotifications().contains { $0.request.identifier == id }
    }

    // Show banners even while the app is open (e.g. break-over while on the break screen).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await MainActor.run { self.onOpen?(id) }
    }
}
