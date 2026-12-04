import Foundation

public enum TimeParser {
    public static func minutes(from string: String) -> Int? {
        let parts = string.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              hour >= 0, hour <= 23,
              minute >= 0, minute <= 59 else {
            return nil
        }
        return hour * 60 + minute
    }

    public static func string(fromMinutes minutes: Int) -> String {
        let clamped = max(0, min(minutes, 23 * 60 + 59))
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }
}

public enum ScheduledReminderKind: Equatable {
    case regular
    case snooze
}

public struct ScheduledReminder: Equatable {
    public let date: Date
    public let kind: ScheduledReminderKind

    public init(date: Date, kind: ScheduledReminderKind) {
        self.date = date
        self.kind = kind
    }
}

public enum CustomTimeIssue: Equatable {
    case invalidFormat
    case outsideActiveWindow
    case insideLunchBreak
    case duplicate

    public var message: String {
        switch self {
        case .invalidFormat: return "时间格式无效"
        case .outsideActiveWindow: return "不在提醒时段内，不会触发"
        case .insideLunchBreak: return "落在午休时段内，将被免打扰过滤"
        case .duplicate: return "与已有时间点重复"
        }
    }
}

public enum ReminderPlanner {
    /// 判断指定日期是否属于已启用的提醒星期。
    public static func isActiveWeekday(_ date: Date, settings: AppSettings, calendar: Calendar) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return settings.activeWeekdays.contains(weekday)
    }

    /// 返回指定日期当天所有需要提醒的时刻（已过滤非活跃星期 / 时段外 / 午休、去重并按时间排序）。
    public static func fireTimes(on date: Date, settings: AppSettings, calendar: Calendar) -> [Date] {
        guard isActiveWeekday(date, settings: settings, calendar: calendar) else {
            return []
        }

        guard let start = TimeParser.minutes(from: settings.activeStart),
              let end = TimeParser.minutes(from: settings.activeEnd),
              start < end else {
            return []
        }

        var result = Set<Int>()

        if settings.intervalMinutes > 0 {
            var current = settings.skipFirstAtStart ? start + settings.intervalMinutes : start
            while current < end {
                result.insert(current)
                current += settings.intervalMinutes
            }
        }

        for time in settings.customTimes {
            if let minute = TimeParser.minutes(from: time), minute >= start, minute < end {
                result.insert(minute)
            }
        }

        if settings.lunchEnabled {
            let lunchStart = TimeParser.minutes(from: settings.lunchStart)
            let lunchEnd = TimeParser.minutes(from: settings.lunchEnd)
            if let lunchStart, let lunchEnd, lunchStart < lunchEnd {
                result = result.filter { !(lunchStart <= $0 && $0 < lunchEnd) }
            }
        }

        let dayStart = calendar.startOfDay(for: date)
        return result.sorted().map { minute in
            dayStart.addingTimeInterval(TimeInterval(minute * 60))
        }
    }

    /// 下一次常规提醒（严格晚于 now），找不到返回 nil。
    public static func nextFireTime(now: Date, settings: AppSettings, calendar: Calendar) -> Date? {
        fireTimes(on: now, settings: settings, calendar: calendar)
            .first { $0 > now }
    }

    /// 综合考虑暂停状态和稍后提醒后的下一次实际提醒。
    public static func effectiveNextReminder(
        now: Date,
        settings: AppSettings,
        snoozeUntil: Date? = nil,
        calendar: Calendar
    ) -> ScheduledReminder? {
        guard !settings.isEffectivelyPaused(at: now) else { return nil }

        let regular = nextFireTime(now: now, settings: settings, calendar: calendar)

        if let snoozeUntil, snoozeUntil > now {
            if let regular {
                if snoozeUntil <= regular {
                    return ScheduledReminder(date: snoozeUntil, kind: .snooze)
                }
            } else {
                return ScheduledReminder(date: snoozeUntil, kind: .snooze)
            }
        }

        guard let regular else { return nil }
        return ScheduledReminder(date: regular, kind: .regular)
    }

    /// 校验某个自定义时间点是否存在冲突或会被过滤。
    public static func customTimeIssue(at index: Int, in settings: AppSettings) -> CustomTimeIssue? {
        guard settings.customTimes.indices.contains(index) else { return nil }
        let raw = settings.customTimes[index]
        guard let minute = TimeParser.minutes(from: raw) else {
            return .invalidFormat
        }

        let duplicateCount = settings.customTimes.compactMap { TimeParser.minutes(from: $0) }
            .filter { $0 == minute }
            .count
        if duplicateCount > 1 {
            return .duplicate
        }

        if let start = TimeParser.minutes(from: settings.activeStart),
           let end = TimeParser.minutes(from: settings.activeEnd),
           start < end,
           !(minute >= start && minute < end) {
            return .outsideActiveWindow
        }

        if settings.lunchEnabled,
           let lunchStart = TimeParser.minutes(from: settings.lunchStart),
           let lunchEnd = TimeParser.minutes(from: settings.lunchEnd),
           lunchStart < lunchEnd,
           lunchStart <= minute && minute < lunchEnd {
            return .insideLunchBreak
        }

        return nil
    }

    /// 规范化自定义时间点（排序并去重）。
    public static func normalizedCustomTimes(_ times: [String]) -> [String] {
        var seen = Set<Int>()
        var valid: [Int] = []
        for time in times {
            if let minute = TimeParser.minutes(from: time), seen.insert(minute).inserted {
                valid.append(minute)
            }
        }
        return valid.sorted().map(TimeParser.string(fromMinutes:))
    }

    /// 智能推荐下一个不冲突且在活跃时段内的自定义时间点。
    public static func suggestedNextCustomTime(for settings: AppSettings) -> String {
        let existing = Set(settings.customTimes.compactMap(TimeParser.minutes(from:)))
        let start = TimeParser.minutes(from: settings.activeStart) ?? (9 * 60)
        let end = TimeParser.minutes(from: settings.activeEnd) ?? (18 * 60)
        let lunchRange: Range<Int>? = {
            guard settings.lunchEnabled,
                  let ls = TimeParser.minutes(from: settings.lunchStart),
                  let le = TimeParser.minutes(from: settings.lunchEnd),
                  ls < le else { return nil }
            return ls..<le
        }()

        let candidates = [
            10 * 60 + 30,
            15 * 60 + 30,
            16 * 60 + 30,
            11 * 60 + 30,
            14 * 60 + 30,
            9 * 60 + 30,
            17 * 60 + 30
        ]

        func isUsable(_ minute: Int) -> Bool {
            guard minute >= start, minute < end else { return false }
            if let lunchRange, lunchRange.contains(minute) { return false }
            return !existing.contains(minute)
        }

        if let match = candidates.first(where: isUsable) {
            return TimeParser.string(fromMinutes: match)
        }

        if start < end {
            var cursor = start + 30
            while cursor < end {
                if isUsable(cursor) {
                    return TimeParser.string(fromMinutes: cursor)
                }
                cursor += 15
            }
        }

        return TimeParser.string(fromMinutes: start)
    }
}
