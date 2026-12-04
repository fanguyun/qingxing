import SwiftUI
import AppKit
import QingXingCore

struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var now = Date()
    @State private var showSchedulePreview = false
    @State private var justCheckedIn = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var theme: AppTheme { model.activeTheme }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if model.shouldShowNotificationPermissionBanner {
                permissionBanner
            }

            countdownCard(now: now)

            todayProgressCard(now: now)

            quickActionsRow(now: now)

            Divider()

            menuActions(now: now)

            Divider()

            quitButton
        }
        .padding(12)
        .frame(width: UIConstants.popoverWidth, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(ticker) { date in
            now = date
        }
        .onAppear {
            now = Date()
            Task { await model.refreshNotificationAuthorizationStatus() }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(theme.gradient)
                Image(systemName: "figure.cooldown")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 22, height: 22)

            Text("轻醒")
                .font(.system(size: 14, weight: .semibold))

            Spacer()

            statusBadge
        }
        .frame(height: 22)
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(statusText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(statusText)
    }

    private var permissionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "bell.slash.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)

            Text(model.isNotificationPermissionDenied ? "系统通知未开启" : "尚未授权系统通知")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)

            Spacer()

            if model.isNotificationPermissionNotDetermined {
                Button("立即允许") {
                    Task { await model.requestNotificationPermission() }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent)
            } else {
                Button("去设置") {
                    model.openSystemNotificationSettings()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.11))
        )
    }

    private func countdownCard(now: Date) -> some View {
        ZStack(alignment: .leading) {
            if model.isEffectivelyPaused(at: now) {
                pausedContent(now: now)
            } else if !model.isActiveWeekdayToday(at: now) {
                restDayContent
            } else if let scheduled = model.nextScheduledReminder(at: now) {
                countdownContent(scheduled: scheduled, now: now)
            } else if model.isAfterActivePeriod(at: now) || model.todayActiveEndDate == nil {
                endedContent
            } else {
                lastReminderPassedContent(now: now)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func countdownContent(scheduled: ScheduledReminder, now: Date) -> some View {
        let isSnooze = scheduled.kind == .snooze
        HStack(spacing: 12) {
            CountdownRing(
                nextDate: scheduled.date,
                previousDate: isSnooze ? nil : model.previousReminderDate(at: now),
                intervalSeconds: TimeInterval(isSnooze ? max(1, model.settings.snoozeMinutes) : max(1, model.settings.intervalMinutes)) * 60,
                now: now,
                theme: theme,
                symbolName: isSnooze ? "bell.badge.clock.fill" : (model.isInLunchNow(at: now) ? "cup.and.saucer.fill" : "hourglass")
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(isSnooze ? "稍后提醒" : (model.isInLunchNow(at: now) ? "午休后提醒" : "下次提醒"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    if isSnooze {
                        Button("取消") {
                            model.cancelSnooze()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Self.timeString(from: scheduled.date))
                        .font(.system(size: 20, weight: .bold))
                        .monospacedDigit()

                    Text("剩 \(Self.countdownString(max(0, scheduled.date.timeIntervalSince(now))))")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func pausedContent(now: Date) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(theme.warning.opacity(0.14))
                Image(systemName: "pause.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.warning)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(model.pauseTitle(at: now))
                    .font(.system(size: 13.5, weight: .semibold))
                Text(model.pauseSubtitle(at: now))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Button("恢复") {
                model.resumeReminders()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var restDayContent: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.primary.opacity(0.07))
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text("今日为非提醒日")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("已按星期计划免打扰，好好休息")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var endedContent: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(theme.accent.opacity(0.14))
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text("今日提醒已结束")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("明天 \(model.settings.activeStart) 继续陪伴你")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func lastReminderPassedContent(now: Date) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(theme.accent.opacity(0.14))
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text("今日最后提醒已过")
                    .font(.system(size: 13.5, weight: .semibold))
                if let end = model.todayActiveEndDate {
                    Text("距时段结束 \(Self.countdownString(max(0, end.timeIntervalSince(now))))")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(theme.accent)
                } else {
                    Text("明天再提醒你")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func todayProgressCard(now: Date) -> some View {
        let fireTimes = model.todayFireTimes(at: now)
        let nextRegular = ReminderPlanner.nextFireTime(now: now, settings: model.settings, calendar: .current)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("今日活动")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("\(model.todayCompletedReminderCount)/\(model.totalReminderCount)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                if model.todaySkippedReminderCount > 0 {
                    Text("跳过 \(model.todaySkippedReminderCount)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 3) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(model.currentCompletedStreak > 0 ? theme.accent : .secondary)
                    Text("连续 \(model.currentCompletedStreak) 天")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(theme.gradient)
                        .frame(width: max(model.todayCompletedReminderCount > 0 ? 8 : 0, proxy.size.width * model.todayCompletionRatio))
                        .animation(.easeInOut(duration: 0.3), value: model.todayCompletionRatio)
                }
            }
            .frame(height: 5)

            if !fireTimes.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showSchedulePreview.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("今日时刻表（剩余 \(model.upcomingFireTimesToday(at: now).count) 次）")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: showSchedulePreview ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showSchedulePreview {
                    scheduleChips(fireTimes: fireTimes, nextRegular: nextRegular, now: now)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
    }

    private func scheduleChips(fireTimes: [Date], nextRegular: Date?, now: Date) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 4)
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(fireTimes, id: \.self) { date in
                let isPast = date <= now
                let isNext = date == nextRegular && !model.isEffectivelyPaused(at: now)
                Text(Self.timeString(from: date))
                    .font(.system(size: 10.5, weight: isNext ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isNext ? .white : (isPast ? .secondary.opacity(0.55) : .primary))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isNext ? theme.accent : Color.primary.opacity(isPast ? 0.03 : 0.06))
                    )
            }
        }
        .padding(.top, 2)
    }

    private func quickActionsRow(now: Date) -> some View {
        let paused = model.isEffectivelyPaused(at: now)
        let hasSnooze = model.activeSnoozeDate(at: now) != nil

        return HStack(spacing: 8) {
            Button {
                model.recordCompletedReminder()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                    justCheckedIn = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        justCheckedIn = false
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: justCheckedIn ? "checkmark.circle.fill" : "figure.walk")
                        .font(.system(size: 12, weight: .semibold))
                    Text(justCheckedIn ? "已打卡 +1" : "起身打卡")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: UIConstants.controlCornerRadius, style: .continuous)
                        .fill(theme.accent)
                )
            }
            .buttonStyle(ScalePressButtonStyle())
            .help("手动记录一次已完成起身活动")

            if paused {
                Button {
                    model.resumeReminders()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("恢复提醒")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: UIConstants.controlCornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
            } else if hasSnooze {
                Button {
                    model.cancelSnooze()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bell.slash")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("取消稍后")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: UIConstants.controlCornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
            } else {
                Button {
                    model.snooze()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("稍后 \(model.settings.snoozeMinutes)m")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: UIConstants.controlCornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
                .help("延迟 \(model.settings.snoozeMinutes) 分钟后提醒")
            }
        }
    }

    private func menuActions(now: Date) -> some View {
        VStack(spacing: 2) {
            if !model.isEffectivelyPaused(at: now) {
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 20)
                        .foregroundStyle(theme.accent)

                    Text("暂停")
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)

                    Spacer()

                    pausePill("1小时") { model.pauseForOneHour() }
                    pausePill("今日") { model.pauseForToday() }
                    pausePill("一直") { model.pauseIndefinitely() }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            } else {
                MenuActionButton(
                    title: "恢复提醒",
                    icon: "play.circle.fill",
                    accent: theme.accent,
                    helpText: "立即恢复按计划提醒"
                ) {
                    model.resumeReminders()
                }
            }

            MenuActionButton(
                title: "预览提醒卡片",
                icon: "sparkles.rectangle.stack",
                accent: theme.accent,
                helpText: "立即弹出一次悬浮提醒卡片"
            ) {
                model.testReminder()
            }

            MenuActionButton(
                title: "打开设置",
                icon: "gearshape.fill",
                accent: theme.accent,
                helpText: "打开轻醒设置与统计窗口"
            ) {
                openSettings()
            }
        }
    }

    private func pausePill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(Color.primary.opacity(0.065))
            )
            .buttonStyle(ScalePressButtonStyle())
    }

    private var quitButton: some View {
        MenuActionButton(
            title: "退出轻醒",
            icon: "power.circle.fill",
            accent: .secondary,
            isDestructive: true,
            helpText: "退出轻醒"
        ) {
            NSApp.terminate(nil)
        }
    }

    private var statusText: String {
        if model.isEffectivelyPaused(at: now) { return "已暂停" }
        if !model.isActiveWeekdayToday(at: now) { return "休息日" }
        if model.activeSnoozeDate(at: now) != nil { return "稍后提醒" }
        if model.isInLunchNow(at: now) { return "午休中" }
        if model.isAfterActivePeriod(at: now) { return "已结束" }
        return "提醒中"
    }

    private var statusColor: Color {
        if model.isEffectivelyPaused(at: now) { return theme.warning }
        if !model.isActiveWeekdayToday(at: now) { return .secondary }
        if model.activeSnoozeDate(at: now) != nil { return theme.accent }
        if model.isInLunchNow(at: now) { return theme.accentSoft }
        if model.isAfterActivePeriod(at: now) { return .secondary }
        return .green
    }

    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "settings")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            model.showSettingsWindow()
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func timeString(from date: Date) -> String {
        timeFormatter.string(from: date)
    }

    private static func countdownString(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded()))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

private struct MenuActionButton: View {
    let title: String
    let icon: String
    let accent: Color
    var isDestructive: Bool = false
    let helpText: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: UIConstants.controlCornerRadius, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.08) : Color.clear)
            )
        }
        .buttonStyle(ScalePressButtonStyle())
        .onHover { hovering in
            isHovering = hovering
        }
        .help(helpText)
    }

    private var iconColor: Color {
        guard isDestructive else { return accent }
        return isHovering ? .red : .secondary
    }
}

private struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
