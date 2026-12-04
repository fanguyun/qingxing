import Foundation
import AppKit
import UserNotifications
import QingXingCore

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let categoryID = "SEDENTARY_REMINDER"
    static let snoozeActionID = "SNOOZE_ACTION"
    static let dismissActionID = "DISMISS_ACTION"
    static let completeActionID = "COMPLETE_ACTION"
    static let skipActionID = "SKIP_ACTION"

    var onSnooze: (() -> Void)?
    var onComplete: (() -> Void)?
    var onSkip: (() -> Void)?
    var onDismiss: (() -> Void)?

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        registerCategory()
    }

    private func registerCategory() {
        let snooze = UNNotificationAction(
            identifier: Self.snoozeActionID,
            title: "稍后提醒",
            options: []
        )
        let dismiss = UNNotificationAction(
            identifier: Self.dismissActionID,
            title: "知道了",
            options: []
        )
        let complete = UNNotificationAction(
            identifier: Self.completeActionID,
            title: "已完成",
            options: []
        )
        let skip = UNNotificationAction(
            identifier: Self.skipActionID,
            title: "跳过",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [complete, snooze, skip, dismiss],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func openSystemNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else { return }
        NSWorkspace.shared.open(url)
    }

    func reschedule(settings: AppSettings, now: Date = Date(), calendar: Calendar = .current) {
        guard settings.deliveryMode.usesSystemNotification, !settings.isPaused else {
            cancelAllReminders()
            return
        }

        let cutoff: Date
        if let pausedUntil = settings.pausedUntil, pausedUntil > now {
            cutoff = pausedUntil
        } else {
            cutoff = now
        }

        let upcoming = ReminderPlanner.fireTimes(on: now, settings: settings, calendar: calendar)
            .filter { $0 > cutoff }

        center.getPendingNotificationRequests { [weak self] requests in
            guard let self else { return }
            let stale = requests
                .filter { $0.identifier.hasPrefix("reminder.") }
                .map { $0.identifier }
            self.center.removePendingNotificationRequests(withIdentifiers: stale)

            for (index, date) in upcoming.enumerated() {
                let components = calendar.dateComponents(
                    [.year, .month, .day, .hour, .minute],
                    from: date
                )
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: components,
                    repeats: false
                )
                let tip = BreakActivityTip.tip(at: index)
                let content = Self.reminderContent(
                    title: tip.title,
                    body: tip.body,
                    soundEnabled: settings.soundEnabled
                )
                let identifier = "reminder.\(index).\(date.timeIntervalSince1970)"
                let request = UNNotificationRequest(
                    identifier: identifier,
                    content: content,
                    trigger: trigger
                )
                self.center.add(request)
            }
        }
    }

    func cancelReminders() {
        center.getPendingNotificationRequests { [weak self] requests in
            guard let self else { return }
            let stale = requests
                .filter { $0.identifier.hasPrefix("reminder.") }
                .map { $0.identifier }
            self.center.removePendingNotificationRequests(withIdentifiers: stale)
        }
    }

    func cancelSnooze() {
        center.getPendingNotificationRequests { [weak self] requests in
            guard let self else { return }
            let stale = requests
                .filter { $0.identifier.hasPrefix("snooze.") }
                .map { $0.identifier }
            self.center.removePendingNotificationRequests(withIdentifiers: stale)
        }
    }

    func cancelAllReminders() {
        cancelReminders()
        cancelSnooze()
    }

    func snooze(minutes: Int, soundEnabled: Bool, enabled: Bool = true) {
        cancelSnooze()
        guard enabled else { return }

        let content = Self.reminderContent(
            title: "久坐提醒（稍后）",
            body: "刚才延后的提醒时间到了，起身活动几分钟吧。",
            soundEnabled: soundEnabled
        )
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(1, minutes) * 60),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: "snooze.\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    private static func reminderContent(
        title: String,
        body: String,
        soundEnabled: Bool
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = soundEnabled ? .default : nil
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = categoryID
        return content
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.content.sound != nil {
            completionHandler([.banner, .sound])
        } else {
            completionHandler([.banner])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        switch response.actionIdentifier {
        case Self.snoozeActionID:
            onSnooze?()
        case Self.completeActionID:
            onComplete?()
        case Self.skipActionID:
            onSkip?()
        case Self.dismissActionID:
            onDismiss?()
        default:
            break
        }
        completionHandler()
    }
}
