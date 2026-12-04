import Foundation

public enum ReminderDeliveryMode: String, Codable, CaseIterable, Equatable, Identifiable {
    case both
    case inAppCard
    case systemNotification

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .both: return "悬浮卡片 + 系统通知"
        case .inAppCard: return "仅悬浮卡片"
        case .systemNotification: return "仅系统通知"
        }
    }

    public var usesInAppCard: Bool {
        self == .both || self == .inAppCard
    }

    public var usesSystemNotification: Bool {
        self == .both || self == .systemNotification
    }
}

public enum Weekday: Int, Codable, CaseIterable, Equatable, Identifiable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1

    public var id: Int { rawValue }

    public var shortName: String {
        switch self {
        case .monday: return "一"
        case .tuesday: return "二"
        case .wednesday: return "三"
        case .thursday: return "四"
        case .friday: return "五"
        case .saturday: return "六"
        case .sunday: return "日"
        }
    }

    public static let allValues: [Int] = [2, 3, 4, 5, 6, 7, 1]
    public static let workdays: [Int] = [2, 3, 4, 5, 6]
}

public struct AppSettings: Codable, Equatable {
    public var activeStart: String
    public var activeEnd: String
    public var intervalMinutes: Int
    public var customTimes: [String]
    public var lunchEnabled: Bool
    public var lunchStart: String
    public var lunchEnd: String
    public var snoozeMinutes: Int
    public var launchAtLogin: Bool
    public var isPaused: Bool
    public var pausedUntil: Date?
    public var themeID: String
    public var hasCompletedOnboarding: Bool
    public var activeWeekdays: [Int]
    public var deliveryMode: ReminderDeliveryMode
    public var soundEnabled: Bool
    public var breakDurationSeconds: Int
    public var showCountdownInMenuBar: Bool
    public var skipFirstAtStart: Bool

    public init(
        activeStart: String = "09:00",
        activeEnd: String = "18:00",
        intervalMinutes: Int = 60,
        customTimes: [String] = [],
        lunchEnabled: Bool = true,
        lunchStart: String = "12:00",
        lunchEnd: String = "13:30",
        snoozeMinutes: Int = 10,
        launchAtLogin: Bool = false,
        isPaused: Bool = false,
        pausedUntil: Date? = nil,
        themeID: String = "sunrise",
        hasCompletedOnboarding: Bool = false,
        activeWeekdays: [Int] = Weekday.allValues,
        deliveryMode: ReminderDeliveryMode = .both,
        soundEnabled: Bool = true,
        breakDurationSeconds: Int = 60,
        showCountdownInMenuBar: Bool = false,
        skipFirstAtStart: Bool = false
    ) {
        self.activeStart = activeStart
        self.activeEnd = activeEnd
        self.intervalMinutes = intervalMinutes
        self.customTimes = customTimes
        self.lunchEnabled = lunchEnabled
        self.lunchStart = lunchStart
        self.lunchEnd = lunchEnd
        self.snoozeMinutes = snoozeMinutes
        self.launchAtLogin = launchAtLogin
        self.isPaused = isPaused
        self.pausedUntil = pausedUntil
        self.themeID = themeID
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.activeWeekdays = activeWeekdays
        self.deliveryMode = deliveryMode
        self.soundEnabled = soundEnabled
        self.breakDurationSeconds = breakDurationSeconds
        self.showCountdownInMenuBar = showCountdownInMenuBar
        self.skipFirstAtStart = skipFirstAtStart
    }

    public static let defaultSettings = AppSettings()

    public func isEffectivelyPaused(at date: Date = Date()) -> Bool {
        if isPaused { return true }
        if let pausedUntil, pausedUntil > date { return true }
        return false
    }

    public func hasActiveTemporaryPause(at date: Date = Date()) -> Bool {
        !isPaused && (pausedUntil.map { $0 > date } ?? false)
    }

    private enum CodingKeys: String, CodingKey {
        case activeStart, activeEnd, intervalMinutes, customTimes
        case lunchEnabled, lunchStart, lunchEnd
        case snoozeMinutes, launchAtLogin, isPaused, pausedUntil, themeID, hasCompletedOnboarding
        case activeWeekdays, deliveryMode, soundEnabled, breakDurationSeconds
        case showCountdownInMenuBar, skipFirstAtStart
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeStart = try container.decodeIfPresent(String.self, forKey: .activeStart) ?? "09:00"
        activeEnd = try container.decodeIfPresent(String.self, forKey: .activeEnd) ?? "18:00"
        intervalMinutes = try container.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 60
        customTimes = try container.decodeIfPresent([String].self, forKey: .customTimes) ?? []
        lunchEnabled = try container.decodeIfPresent(Bool.self, forKey: .lunchEnabled) ?? true
        lunchStart = try container.decodeIfPresent(String.self, forKey: .lunchStart) ?? "12:00"
        lunchEnd = try container.decodeIfPresent(String.self, forKey: .lunchEnd) ?? "13:30"
        snoozeMinutes = try container.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 10
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        pausedUntil = try container.decodeIfPresent(Date.self, forKey: .pausedUntil)
        themeID = try container.decodeIfPresent(String.self, forKey: .themeID) ?? "sunrise"
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        activeWeekdays = try container.decodeIfPresent([Int].self, forKey: .activeWeekdays) ?? Weekday.allValues
        deliveryMode = try container.decodeIfPresent(ReminderDeliveryMode.self, forKey: .deliveryMode) ?? .both
        soundEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        breakDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .breakDurationSeconds) ?? 60
        showCountdownInMenuBar = try container.decodeIfPresent(Bool.self, forKey: .showCountdownInMenuBar) ?? false
        skipFirstAtStart = try container.decodeIfPresent(Bool.self, forKey: .skipFirstAtStart) ?? false
    }
}
