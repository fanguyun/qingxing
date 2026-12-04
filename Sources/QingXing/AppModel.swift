import Foundation
import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications
import QingXingCore

struct DailyReminderStat: Identifiable {
    let date: Date
    let completed: Int
    let skipped: Int

    var id: Date { date }
    var total: Int { completed + skipped }
}

final class AppModel: ObservableObject {
    @Published private(set) var settings: AppSettings {
        didSet {
            store.save(settings)
            rescheduleAll()
        }
    }

    let store = SettingsStore()
    let historyStore = ReminderHistoryStore()
    let notificationManager = NotificationManager()
    let inAppScheduler = InAppReminderScheduler()
    let onboardingPresenter = OnboardingPresenter()

    @Published private(set) var reminderHistory: ReminderHistory {
        didSet {
            historyStore.save(reminderHistory)
        }
    }

    @Published private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var launchAtLoginWarning: String?
    @Published private(set) var snoozeUntil: Date?
    @Published private(set) var menuBarNow: Date = Date()

    private var pauseExpiryTimer: Timer?
    private var menuBarRefreshTimer: Timer?

    init() {
        var loadedSettings = store.load()
        if store.hasStoredSettings() {
            loadedSettings.hasCompletedOnboarding = true
        }
        if let pausedUntil = loadedSettings.pausedUntil, pausedUntil <= Date() {
            loadedSettings.pausedUntil = nil
        }
        settings = loadedSettings
        reminderHistory = historyStore.load()

        notificationManager.onSnooze = { [weak self] in
            Task { @MainActor in
                self?.snooze()
            }
        }
        notificationManager.onComplete = { [weak self] in
            Task { @MainActor in
                self?.inAppScheduler.dismissActiveCard()
                self?.recordCompletedReminder()
            }
        }
        notificationManager.onSkip = { [weak self] in
            Task { @MainActor in
                self?.inAppScheduler.dismissActiveCard()
                self?.recordSkippedReminder()
            }
        }
        notificationManager.onDismiss = { [weak self] in
            Task { @MainActor in
                self?.inAppScheduler.dismissActiveCard()
            }
        }

        inAppScheduler.configure(
            onSnooze: { [weak self] in
                self?.snooze()
            },
            onComplete: { [weak self] in
                self?.recordCompletedReminder()
            },
            onSkip: { [weak self] in
                self?.recordSkippedReminder()
            },
            onSnoozeFired: { [weak self] in
                self?.snoozeUntil = nil
            }
        )

        Task { await refreshNotificationAuthorizationStatus() }
        rescheduleAll()
        startMenuBarRefreshTimer()
        observeSystemEvents()

        if !settings.hasCompletedOnboarding {
            DispatchQueue.main.async { [weak self] in
                self?.showOnboarding()
            }
        }
    }

    deinit {
        pauseExpiryTimer?.invalidate()
        menuBarRefreshTimer?.invalidate()
    }

    var isPaused: Bool {
        isEffectivelyPaused(at: menuBarNow)
    }

    func isEffectivelyPaused(at date: Date = Date()) -> Bool {
        settings.isEffectivelyPaused(at: date)
    }

    var activeTheme: AppTheme {
        AppTheme(rawValue: settings.themeID) ?? .sunrise
    }

    var menuBarSymbol: String {
        if isEffectivelyPaused(at: menuBarNow) { return "pause.circle.fill" }
        if !isActiveWeekdayToday(at: menuBarNow) { return "calendar.badge.clock" }
        if isInLunchNow(at: menuBarNow) { return "cup.and.saucer.fill" }
        if activeSnoozeDate(at: menuBarNow) != nil { return "bell.badge.clock.fill" }
        return "figure.cooldown"
    }

    var menuBarTint: Color {
        if isEffectivelyPaused(at: menuBarNow) { return .secondary }
        if !isActiveWeekdayToday(at: menuBarNow) { return .secondary }
        if isInLunchNow(at: menuBarNow) { return activeTheme.accentSoft }
        return activeTheme.accent
    }

    var menuBarCountdownText: String? {
        guard settings.showCountdownInMenuBar else { return nil }
        guard !isEffectivelyPaused(at: menuBarNow),
              isActiveWeekdayToday(at: menuBarNow),
              let next = nextScheduledReminder(at: menuBarNow) else {
            return nil
        }
        let remaining = max(0, next.date.timeIntervalSince(menuBarNow))
        let totalMinutes = Int(ceil(remaining / 60))
        if totalMinutes <= 1 {
            return "<1m"
        }
        if totalMinutes >= 60 {
            let h = totalMinutes / 60
            let m = totalMinutes % 60
            return m == 0 ? "\(h)h" : "\(h)h\(m)m"
        }
        return "\(totalMinutes)m"
    }

    var todayCompletedReminderCount: Int {
        reminderHistory.day(for: historyStore.dayKey()).completed
    }

    var todaySkippedReminderCount: Int {
        reminderHistory.day(for: historyStore.dayKey()).skipped
    }

    var totalCompletedAllTime: Int {
        reminderHistory.totalCompleted
    }

    var totalReminderCount: Int {
        todayFireTimes().count
    }

    var todayCompletionRatio: Double {
        guard totalReminderCount > 0 else { return 0 }
        return min(1, Double(todayCompletedReminderCount) / Double(totalReminderCount))
    }

    var recentSevenDayStats: [DailyReminderStat] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset - 6, to: today) ?? today
            let day = reminderHistory.day(for: historyStore.dayKey(for: date))
            return DailyReminderStat(date: date, completed: day.completed, skipped: day.skipped)
        }
    }

    var currentCompletedStreak: Int {
        let calendar = Calendar.current
        var cursor = calendar.startOfDay(for: Date())
        if reminderHistory.day(for: historyStore.dayKey(for: cursor)).completed == 0 {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        var streak = 0
        while reminderHistory.day(for: historyStore.dayKey(for: cursor)).completed > 0 {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    var weeklyCompletedCount: Int {
        recentSevenDayStats.reduce(0) { $0 + $1.completed }
    }

    var weeklySkippedCount: Int {
        recentSevenDayStats.reduce(0) { $0 + $1.skipped }
    }

    var weeklyCompletionRate: Double? {
        let total = weeklyCompletedCount + weeklySkippedCount
        guard total > 0 else { return nil }
        return Double(weeklyCompletedCount) / Double(total)
    }

    func activeSnoozeDate(at now: Date = Date()) -> Date? {
        guard let snoozeUntil, snoozeUntil > now else { return nil }
        return snoozeUntil
    }

    func isActiveWeekdayToday(at now: Date = Date()) -> Bool {
        ReminderPlanner.isActiveWeekday(now, settings: settings, calendar: .current)
    }

    func todayFireTimes(at now: Date = Date()) -> [Date] {
        ReminderPlanner.fireTimes(on: now, settings: settings, calendar: .current)
    }

    func upcomingFireTimesToday(at now: Date = Date()) -> [Date] {
        todayFireTimes(at: now).filter { $0 > now }
    }

    func nextScheduledReminder(at now: Date = Date()) -> ScheduledReminder? {
        ReminderPlanner.effectiveNextReminder(
            now: now,
            settings: settings,
            snoozeUntil: activeSnoozeDate(at: now),
            calendar: .current
        )
    }

    var nextReminderDate: Date? {
        nextScheduledReminder(at: Date())?.date
    }

    func previousReminderDate(at now: Date = Date()) -> Date? {
        todayFireTimes(at: now).last { $0 <= now }
    }

    func isInLunchNow(at date: Date = Date()) -> Bool {
        guard settings.lunchEnabled,
              let start = TimeParser.minutes(from: settings.lunchStart),
              let end = TimeParser.minutes(from: settings.lunchEnd),
              start < end else { return false }
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return start <= now && now < end
    }

    var isInLunchNow: Bool {
        isInLunchNow(at: Date())
    }

    func isAfterActivePeriod(at date: Date = Date()) -> Bool {
        guard let start = TimeParser.minutes(from: settings.activeStart),
              let end = TimeParser.minutes(from: settings.activeEnd),
              start < end else { return false }
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return now >= end
    }

    var isAfterActivePeriod: Bool {
        isAfterActivePeriod(at: Date())
    }

    var todayActiveEndDate: Date? {
        guard let start = TimeParser.minutes(from: settings.activeStart),
              let end = TimeParser.minutes(from: settings.activeEnd),
              start < end else { return nil }
        let calendar = Calendar.current
        let day = calendar.dateComponents([.year, .month, .day], from: Date())
        var components = DateComponents()
        components.year = day.year
        components.month = day.month
        components.day = day.day
        components.hour = end / 60
        components.minute = end % 60
        return calendar.date(from: components)
    }

    func pauseTitle(at now: Date = Date()) -> String {
        if settings.isPaused {
            return "已暂停提醒"
        }
        if let until = settings.pausedUntil, until > now {
            let calendar = Calendar.current
            if !calendar.isDate(until, inSameDayAs: now) {
                return "今日不再提醒"
            }
            return "暂停至 \(Self.shortTimeString(from: until))"
        }
        return "已暂停提醒"
    }

    func pauseSubtitle(at now: Date = Date()) -> String {
        if settings.isPaused {
            return "手动恢复后继续按计划提醒"
        }
        if let until = settings.pausedUntil, until > now {
            let calendar = Calendar.current
            if !calendar.isDate(until, inSameDayAs: now) {
                return "明天将自动恢复提醒"
            }
            let mins = max(1, Int(ceil(until.timeIntervalSince(now) / 60)))
            return "约 \(mins) 分钟后自动恢复"
        }
        return "恢复后继续提醒"
    }

    func update(_ mutate: (inout AppSettings) -> Void) {
        var value = settings
        mutate(&value)
        settings = value
    }

    func togglePause() {
        if isEffectivelyPaused(at: Date()) {
            resumeReminders()
        } else {
            pauseForToday()
        }
    }

    func pauseForOneHour() {
        snoozeUntil = nil
        notificationManager.cancelSnooze()
        inAppScheduler.dismissActiveCard()
        update {
            $0.isPaused = false
            $0.pausedUntil = Date().addingTimeInterval(3600)
        }
    }

    func pauseForToday() {
        let calendar = Calendar.current
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))
            ?? Date().addingTimeInterval(12 * 3600)
        snoozeUntil = nil
        notificationManager.cancelSnooze()
        inAppScheduler.dismissActiveCard()
        update {
            $0.isPaused = false
            $0.pausedUntil = tomorrowStart
        }
    }

    func pauseIndefinitely() {
        snoozeUntil = nil
        notificationManager.cancelSnooze()
        inAppScheduler.dismissActiveCard()
        update {
            $0.isPaused = true
            $0.pausedUntil = nil
        }
    }

    func resumeReminders() {
        update {
            $0.isPaused = false
            $0.pausedUntil = nil
        }
    }

    func testReminder() {
        inAppScheduler.showTestReminder(settings: settings)
    }

    func snooze() {
        let minutes = max(1, settings.snoozeMinutes)
        let target = Date().addingTimeInterval(TimeInterval(minutes * 60))
        snoozeUntil = target
        notificationManager.snooze(
            minutes: minutes,
            soundEnabled: settings.soundEnabled,
            enabled: settings.deliveryMode.usesSystemNotification
        )
        inAppScheduler.snooze(until: target, settings: settings)
        menuBarNow = Date()
    }

    func cancelSnooze() {
        snoozeUntil = nil
        notificationManager.cancelSnooze()
        inAppScheduler.reschedule(settings: settings, snoozeUntil: nil)
        menuBarNow = Date()
    }

    func recordCompletedReminder() {
        if snoozeUntil != nil {
            snoozeUntil = nil
            notificationManager.cancelSnooze()
        }
        var history = reminderHistory
        history.recordCompleted(on: historyStore.dayKey())
        reminderHistory = history
        menuBarNow = Date()
    }

    func recordSkippedReminder() {
        if snoozeUntil != nil {
            snoozeUntil = nil
            notificationManager.cancelSnooze()
        }
        var history = reminderHistory
        history.recordSkipped(on: historyStore.dayKey())
        reminderHistory = history
        menuBarNow = Date()
    }

    func clearReminderHistory() {
        reminderHistory = ReminderHistory()
    }

    func refreshNotificationAuthorizationStatus() async {
        let status = await notificationManager.currentAuthorizationStatus()
        await MainActor.run {
            self.notificationAuthorizationStatus = status
        }
    }

    func requestNotificationPermission() async {
        await notificationManager.requestAuthorization()
        await refreshNotificationAuthorizationStatus()
    }

    func openSystemNotificationSettings() {
        notificationManager.openSystemNotificationSettings()
    }

    var notificationPermissionLabel: String {
        switch notificationAuthorizationStatus {
        case .notDetermined: return "尚未选择"
        case .denied: return "未开启"
        case .authorized, .provisional: return "已开启"
        @unknown default: return "状态未知"
        }
    }

    var notificationPermissionColor: Color {
        switch notificationAuthorizationStatus {
        case .notDetermined: return .secondary
        case .denied: return .orange
        case .authorized, .provisional: return .green
        @unknown default: return .secondary
        }
    }

    var isNotificationPermissionDenied: Bool {
        notificationAuthorizationStatus == .denied
    }

    var isNotificationPermissionNotDetermined: Bool {
        notificationAuthorizationStatus == .notDetermined
    }

    var shouldShowNotificationPermissionBanner: Bool {
        settings.deliveryMode.usesSystemNotification &&
            (isNotificationPermissionDenied || isNotificationPermissionNotDetermined)
    }

    func showOnboarding() {
        onboardingPresenter.show(model: self) { [weak self] in
            self?.update { $0.hasCompletedOnboarding = true }
        }
    }

    func showSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.title == "轻醒设置" {
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            return
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginWarning = nil
            update { $0.launchAtLogin = enabled }
        } catch {
            launchAtLoginWarning = "无法修改登录项，请在系统设置中检查“登录项”权限。"
            update { $0.launchAtLogin = false }
        }
    }

    private func rescheduleAll() {
        let now = Date()
        if let snoozeUntil, snoozeUntil <= now {
            self.snoozeUntil = nil
        }
        notificationManager.reschedule(settings: settings, now: now)
        inAppScheduler.reschedule(settings: settings, snoozeUntil: activeSnoozeDate(at: now))
        schedulePauseExpiryIfNeeded(now: now)
        menuBarNow = now
    }

    private func schedulePauseExpiryIfNeeded(now: Date) {
        pauseExpiryTimer?.invalidate()
        pauseExpiryTimer = nil

        guard !settings.isPaused, let until = settings.pausedUntil, until > now else { return }
        let timer = Timer(fire: until.addingTimeInterval(0.5), interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.clearExpiredTemporaryPauseIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        pauseExpiryTimer = timer
    }

    private func clearExpiredTemporaryPauseIfNeeded() {
        let now = Date()
        if let until = settings.pausedUntil, until <= now {
            update { $0.pausedUntil = nil }
        } else {
            rescheduleAll()
        }
    }

    private func startMenuBarRefreshTimer() {
        menuBarRefreshTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Date()
            if let until = self.settings.pausedUntil, until <= now {
                self.clearExpiredTemporaryPauseIfNeeded()
                return
            }
            if let snoozeUntil = self.snoozeUntil, snoozeUntil <= now {
                self.snoozeUntil = nil
            }
            self.menuBarNow = now
        }
        RunLoop.main.add(timer, forMode: .common)
        menuBarRefreshTimer = timer
    }

    private func observeSystemEvents() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.clearExpiredTemporaryPauseIfNeeded()
        }

        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.clearExpiredTemporaryPauseIfNeeded()
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { await self.refreshNotificationAuthorizationStatus() }
        }
    }

    private static let shortTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func shortTimeString(from date: Date) -> String {
        shortTimeFormatter.string(from: date)
    }
}
