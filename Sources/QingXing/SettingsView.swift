import SwiftUI
import AppKit
import Luminare
import QingXingCore

enum SettingsTab: String, CaseIterable, Identifiable {
    case schedule = "提醒计划"
    case preferences = "提醒与外观"
    case statistics = "习惯统计"

    var id: String { rawValue }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var selectedTab: SettingsTab = .schedule

    private var theme: AppTheme { model.activeTheme }

    var body: some View {
        LuminareView {
            VStack(spacing: 0) {
                headerView
                    .padding(.horizontal, 21)
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .overlay(alignment: .bottom) {
                        Divider()
                            .padding(.horizontal, 16)
                    }
                    .shadow(color: Color.black.opacity(0.05), radius: 3, y: 2)

                tabPicker
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 0) {
                        ScrollViewScrollerStyle()
                            .frame(width: 0, height: 0)

                        LuminareSectionStack {
                            switch selectedTab {
                            case .schedule:
                                scheduleSections
                            case .preferences:
                                preferencesSections
                            case .statistics:
                                statisticsSections
                            }
                        }
                        .animation(.easeInOut(duration: 0.18), value: selectedTab)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                    }
                }
            }
        }
        .frame(minWidth: 580, idealWidth: 580, minHeight: 620, idealHeight: 680)
        .luminareTint(overridingWith: theme.accent)
    }

    // MARK: - Header & Tabs

    private var headerView: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.gradient)
                Image(systemName: "figure.cooldown")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text("轻醒")
                    .font(.title3.weight(.semibold))
                Text("轻健康 · 久坐与微休息提醒")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.testReminder()
            } label: {
                Label("预览提醒", systemImage: "bell.badge.fill")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("立即在屏幕右上角预览悬浮提醒卡片")
        }
    }

    private var tabPicker: some View {
        Picker("页面", selection: $selectedTab) {
            ForEach(SettingsTab.allCases) { tab in
                Text(tab.rawValue)
                    .tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("设置页面")
    }

    // MARK: - Tab 1: 提醒计划

    @ViewBuilder
    private var scheduleSections: some View {
        LuminareSection("今日计划预览", "调整下方时段、间隔或午休后，这里会实时更新") {
            SchedulePreviewCard(model: model, theme: theme)
        }

        LuminareSection("提醒时段与周期", "仅在选中的星期与时间段内发出提醒") {
            HStack(spacing: 6) {
                Text("快捷时段")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                presetButton("早九晚六", isActive: model.settings.activeStart == "09:00" && model.settings.activeEnd == "18:00") {
                    model.update {
                        $0.activeStart = "09:00"
                        $0.activeEnd = "18:00"
                    }
                }
                presetButton("早九半晚六半", isActive: model.settings.activeStart == "09:30" && model.settings.activeEnd == "18:30") {
                    model.update {
                        $0.activeStart = "09:30"
                        $0.activeEnd = "18:30"
                    }
                }
                presetButton("早十晚七", isActive: model.settings.activeStart == "10:00" && model.settings.activeEnd == "19:00") {
                    model.update {
                        $0.activeStart = "10:00"
                        $0.activeEnd = "19:00"
                    }
                }
            }
            .padding(.vertical, 2)

            LuminareCompose("开始时间") {
                TimeStepper(time: timeBinding(\.activeStart))
            }
            LuminareCompose("结束时间") {
                TimeStepper(time: timeBinding(\.activeEnd))
            }

            if let warning = reminderTimeWarning {
                SettingsWarningText(warning)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("提醒星期")
                        .font(.system(size: 13))
                    Spacer()
                    presetButton("工作日", isActive: Set(model.settings.activeWeekdays) == Set(Weekday.workdays)) {
                        model.update { $0.activeWeekdays = Weekday.workdays }
                    }
                    presetButton("每天", isActive: Set(model.settings.activeWeekdays) == Set(Weekday.allValues)) {
                        model.update { $0.activeWeekdays = Weekday.allValues }
                    }
                }

                HStack(spacing: 6) {
                    ForEach(Weekday.allCases) { day in
                        let selected = model.settings.activeWeekdays.contains(day.rawValue)
                        Button {
                            toggleWeekday(day.rawValue)
                        } label: {
                            Text("周\(day.shortName)")
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? theme.accent : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("周\(day.shortName)")
                    }
                }

                if model.settings.activeWeekdays.isEmpty {
                    SettingsWarningText("未选择任何星期，提醒将不会自动触发")
                }
            }
            .padding(.vertical, 4)
        }

        LuminareSection("提醒间隔", "按固定间隔步进生成提醒时刻") {
            HStack(spacing: 6) {
                ForEach([30, 45, 60, 90], id: \.self) { minutes in
                    presetButton("\(minutes) 分钟", isActive: model.settings.intervalMinutes == minutes) {
                        model.update { $0.intervalMinutes = minutes }
                    }
                }
                Spacer()
            }

            HStack(spacing: 12) {
                Slider(value: intervalSliderBinding, in: 5...180, step: 5)
                Text("\(model.settings.intervalMinutes) 分钟")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
            }

            LuminareToggle("跳过开始时刻本身", isOn: skipFirstAtStartBinding)
        }

        LuminareSection("午休免打扰") {
            LuminareToggle("启用午休免打扰", isOn: lunchEnabledBinding)
            if model.settings.lunchEnabled {
                LuminareCompose("午休开始") {
                    TimeStepper(time: timeBinding(\.lunchStart))
                }
                LuminareCompose("午休结束") {
                    TimeStepper(time: timeBinding(\.lunchEnd))
                }

                if let warning = lunchTimeWarning {
                    SettingsWarningText(warning)
                }
            }
        }

        LuminareSection("自定义时间点", "在固定间隔之外，额外指定固定时刻提醒") {
            if model.settings.customTimes.isEmpty {
                Text("未添加自定义时间点")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.settings.customTimes.indices, id: \.self) { index in
                    let issue = ReminderPlanner.customTimeIssue(at: index, in: model.settings)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("时间点 \(index + 1)")
                            Spacer()
                            TimeStepper(time: customTimeBinding(index))
                            Button {
                                model.update {
                                    guard $0.customTimes.indices.contains(index) else { return }
                                    $0.customTimes.remove(at: index)
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red.opacity(0.85))
                            }
                            .buttonStyle(.borderless)
                            .help("删除此时间点")
                        }
                        if let issue {
                            SettingsWarningText(issue.message)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                LuminareButton("添加时间点", label: {
                    Image(systemName: "plus")
                }, action: {
                    addTimePoint()
                })

                if model.settings.customTimes.count > 1 {
                    LuminareButton("排序去重", label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }, action: {
                        model.update { $0.customTimes = ReminderPlanner.normalizedCustomTimes($0.customTimes) }
                    })
                }
            }
        }
    }

    // MARK: - Tab 2: 提醒与外观

    @ViewBuilder
    private var preferencesSections: some View {
        LuminareSection("提醒方式与节奏", "悬浮卡片不会抢占当前应用的键盘焦点") {
            VStack(alignment: .leading, spacing: 8) {
                Text("触发方式")
                    .font(.system(size: 13))
                HStack(spacing: 8) {
                    ForEach(ReminderDeliveryMode.allCases) { mode in
                        let selected = model.settings.deliveryMode == mode
                        Button {
                            model.update { $0.deliveryMode = mode }
                        } label: {
                            Text(mode.displayName)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? theme.accent : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.vertical, 2)

            LuminareToggle("提醒提示音", isOn: soundEnabledBinding)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("卡片微休息倒计时")
                        .font(.system(size: 13))
                    Spacer()
                    ForEach([30, 60, 120, 180], id: \.self) { seconds in
                        let label = seconds >= 60 ? "\(seconds / 60) 分钟" : "\(seconds) 秒"
                        presetButton(label, isActive: model.settings.breakDurationSeconds == seconds) {
                            model.update { $0.breakDurationSeconds = seconds }
                        }
                    }
                }
            }
            .padding(.vertical, 2)

            LuminareCompose("稍后提醒延迟") {
                HStack(spacing: 10) {
                    Slider(value: snoozeSliderBinding, in: 1...60, step: 1)
                        .frame(width: 170)
                    Text("\(model.settings.snoozeMinutes) 分钟")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 54, alignment: .trailing)
                }
            }
        }

        LuminareSection("配色方案", "实时切换倒计时圆环、状态栏图标与悬浮卡片主题色") {
            ThemePreviewCard(theme: theme)

            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(AppTheme.allCases) { candidate in
                    let isSelected = candidate.rawValue == model.settings.themeID
                    Button {
                        model.update { $0.themeID = candidate.rawValue }
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(candidate.gradient)
                                .frame(width: 16, height: 16)
                            Text(candidate.displayName)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(candidate.accent)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? candidate.accent.opacity(0.12) : Color.primary.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? candidate.accent : Color.primary.opacity(0.06), lineWidth: isSelected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        LuminareSection("菜单栏与系统") {
            LuminareToggle("在顶部菜单栏显示倒计时", isOn: showCountdownInMenuBarBinding)
            LuminareToggle("登录时自动启动", isOn: launchAtLoginBinding)

            if let warning = model.launchAtLoginWarning {
                SettingsWarningText(warning)
            }

            LuminareCompose("系统通知权限") {
                HStack(spacing: 8) {
                    Text(model.notificationPermissionLabel)
                        .font(.system(size: 13))
                        .foregroundStyle(model.notificationPermissionColor)
                    Spacer()
                    if model.isNotificationPermissionDenied {
                        Button("打开系统设置") {
                            model.openSystemNotificationSettings()
                        }
                        .buttonStyle(.link)
                    } else if model.isNotificationPermissionNotDetermined {
                        Button("允许通知") {
                            Task { await model.requestNotificationPermission() }
                        }
                        .buttonStyle(.link)
                    }
                }
            }

            HStack(spacing: 8) {
                LuminareButton("预览悬浮提醒", label: {
                    Image(systemName: "bell.badge.fill")
                }, action: {
                    model.testReminder()
                })

                LuminareButton("查看欢迎引导", label: {
                    Image(systemName: "sparkles")
                }, action: {
                    model.showOnboarding()
                })
            }
        }
    }

    // MARK: - Tab 3: 习惯统计

    @ViewBuilder
    private var statisticsSections: some View {
        LuminareSection("今日概览", "今天对久坐提醒的完成进度") {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(theme.accent.opacity(0.18), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: model.todayCompletionRatio)
                        .stroke(
                            theme.gradient,
                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.35), value: model.todayCompletionRatio)

                    VStack(spacing: 1) {
                        Text("\(Int((model.todayCompletionRatio * 100).rounded()))%")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                        Text("达成")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 64, height: 64)

                HStack(spacing: 10) {
                    StatItem(
                        value: "\(model.todayCompletedReminderCount)",
                        label: "已完成",
                        color: theme.accent
                    )
                    StatItem(
                        value: "\(model.todaySkippedReminderCount)",
                        label: "已跳过",
                        color: .orange
                    )
                    StatItem(
                        value: "\(model.totalReminderCount)",
                        label: "今日计划",
                        color: .secondary
                    )
                }
            }
            .padding(.vertical, 4)
        }

        LuminareSection("习惯趋势", "最近 7 天的坚持情况") {
            HabitFeedbackView(model: model)
        }
    }

    // MARK: - Small UI Helpers

    private func presetButton(_ title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
            .foregroundStyle(isActive ? .white : .secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule().fill(isActive ? theme.accent : Color.primary.opacity(0.065))
            )
            .buttonStyle(.plain)
    }

    private func toggleWeekday(_ rawValue: Int) {
        model.update { settings in
            if let existingIndex = settings.activeWeekdays.firstIndex(of: rawValue) {
                settings.activeWeekdays.remove(at: existingIndex)
            } else {
                settings.activeWeekdays.append(rawValue)
            }
        }
    }
}

private struct SchedulePreviewCard: View {
    @ObservedObject var model: AppModel
    let theme: AppTheme

    var body: some View {
        let now = Date()
        let fireTimes = model.todayFireTimes(at: now)
        let nextRegular = ReminderPlanner.nextFireTime(now: now, settings: model.settings, calendar: .current)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !model.isActiveWeekdayToday(at: now) {
                    Label("今日不在已选提醒星期内", systemImage: "calendar.badge.clock")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if fireTimes.isEmpty {
                    Label("当前配置下今日无提醒时刻", systemImage: "exclamationmark.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.orange)
                } else {
                    Label("今日共计划 \(fireTimes.count) 次提醒", systemImage: "clock.badge.checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                Spacer()

                if let nextRegular, !model.isEffectivelyPaused(at: now) {
                    Text("下次 \(AppModel.shortTimeString(from: nextRegular))")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }
            }

            if !fireTimes.isEmpty {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(fireTimes, id: \.self) { date in
                        let isPast = date <= now
                        let isNext = date == nextRegular && !model.isEffectivelyPaused(at: now)
                        Text(AppModel.shortTimeString(from: date))
                            .font(.system(size: 11, weight: isNext ? .semibold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(isNext ? .white : (isPast ? .secondary.opacity(0.55) : .primary))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isNext ? theme.accent : Color.primary.opacity(isPast ? 0.03 : 0.06))
                            )
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
    }
}

private struct ScrollViewScrollerStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            var candidate: NSView? = nsView.superview
            while let view = candidate {
                if let scrollView = view as? NSScrollView {
                    scrollView.scrollerStyle = .overlay
                    scrollView.autohidesScrollers = true
                    scrollView.verticalScroller?.controlSize = .mini
                    break
                }
                candidate = view.superview
            }
        }
    }
}

private struct StatItem: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

private struct ThemePreviewCard: View {
    let theme: AppTheme

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(theme.gradient)
                .frame(height: 3)

            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.12))
                    Circle()
                        .stroke(theme.accent.opacity(0.28), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: 0.65)
                        .stroke(
                            theme.gradient,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "figure.cooldown")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text(theme.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("圆环、菜单栏图标与毛玻璃悬浮提醒卡片实时预览")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("休息 1m")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(theme.accent)
                    )
            }
            .padding(12)
        }
        .background(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .clipShape(RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}

private struct SettingsWarningText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.orange)
        .padding(.horizontal, 4)
    }
}

private struct TimeStepper: View {
    @Binding var time: String
    var step: Int = 5

    @State private var text: String
    @State private var showInvalidHint = false
    @FocusState private var isFocused: Bool

    init(time: Binding<String>, step: Int = 5) {
        self._time = time
        self.step = step
        self._text = State(initialValue: Self.formatted(time.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Button {
                    adjust(by: -step)
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(TimeStepperButtonStyle())

                TextField("HH:mm", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(width: 54)
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onChange(of: isFocused) { _, focused in
                        if !focused { commit() }
                    }
                    .onKeyPress(.upArrow) {
                        adjust(by: step)
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        adjust(by: -step)
                        return .handled
                    }

                Button {
                    adjust(by: step)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(TimeStepperButtonStyle())
            }

            if showInvalidHint {
                Text("请输入 00:00–23:59")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: time) { _, newValue in
            guard !isFocused else { return }
            text = Self.formatted(newValue)
        }
        .onChange(of: text) { _, newValue in
            guard let minutes = TimeParser.minutes(from: newValue) else {
                showInvalidHint = !newValue.isEmpty
                return
            }
            showInvalidHint = false
            let formatted = TimeParser.string(fromMinutes: minutes)
            if time != formatted {
                time = formatted
            }
            if text != formatted {
                text = formatted
            }
        }
    }

    private func adjust(by delta: Int) {
        guard let current = TimeParser.minutes(from: text) else {
            text = Self.formatted(time)
            showInvalidHint = true
            return
        }

        showInvalidHint = false
        let clamped = max(0, min(23 * 60 + 59, current + delta))
        let newValue = TimeParser.string(fromMinutes: clamped)
        time = newValue
        text = newValue
    }

    private func commit() {
        guard let minutes = TimeParser.minutes(from: text) else {
            text = Self.formatted(time)
            showInvalidHint = true
            return
        }

        showInvalidHint = false
        let newValue = TimeParser.string(fromMinutes: minutes)
        time = newValue
        text = newValue
    }

    private static func formatted(_ value: String) -> String {
        guard let minutes = TimeParser.minutes(from: value) else { return "09:00" }
        return TimeParser.string(fromMinutes: minutes)
    }
}

private struct TimeStepperButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.06))
            )
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
    }
}

private extension SettingsView {
    var intervalSliderBinding: Binding<Double> {
        Binding(
            get: { Double(model.settings.intervalMinutes) },
            set: { newValue in model.update { $0.intervalMinutes = Int(newValue.rounded()) } }
        )
    }

    var snoozeSliderBinding: Binding<Double> {
        Binding(
            get: { Double(model.settings.snoozeMinutes) },
            set: { newValue in model.update { $0.snoozeMinutes = Int(newValue.rounded()) } }
        )
    }

    var lunchEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.settings.lunchEnabled },
            set: { newValue in model.update { $0.lunchEnabled = newValue } }
        )
    }

    var skipFirstAtStartBinding: Binding<Bool> {
        Binding(
            get: { model.settings.skipFirstAtStart },
            set: { newValue in model.update { $0.skipFirstAtStart = newValue } }
        )
    }

    var soundEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.settings.soundEnabled },
            set: { newValue in model.update { $0.soundEnabled = newValue } }
        )
    }

    var showCountdownInMenuBarBinding: Binding<Bool> {
        Binding(
            get: { model.settings.showCountdownInMenuBar },
            set: { newValue in model.update { $0.showCountdownInMenuBar = newValue } }
        )
    }

    var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { model.settings.launchAtLogin },
            set: { newValue in model.setLaunchAtLogin(newValue) }
        )
    }

    var reminderTimeWarning: String? {
        guard let start = TimeParser.minutes(from: model.settings.activeStart),
              let end = TimeParser.minutes(from: model.settings.activeEnd) else {
            return "请输入有效的时间格式 HH:mm"
        }
        guard start < end else { return "开始时间必须早于结束时间" }
        return nil
    }

    var lunchTimeWarning: String? {
        guard model.settings.lunchEnabled else { return nil }
        guard let start = TimeParser.minutes(from: model.settings.lunchStart),
              let end = TimeParser.minutes(from: model.settings.lunchEnd) else {
            return "请输入有效的时间格式 HH:mm"
        }
        guard start < end else { return "午休开始必须早于结束时间" }

        if let activeStart = TimeParser.minutes(from: model.settings.activeStart),
           let activeEnd = TimeParser.minutes(from: model.settings.activeEnd),
           activeStart < activeEnd {
            let isInside = start >= activeStart && end <= activeEnd
            if !isInside { return "午休时段应位于提醒时段内" }
        }
        return nil
    }

    func addTimePoint() {
        let suggested = ReminderPlanner.suggestedNextCustomTime(for: model.settings)
        model.update { $0.customTimes.append(suggested) }
    }

    func timeBinding(_ keyPath: WritableKeyPath<AppSettings, String>) -> Binding<String> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { newValue in
                model.update { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    func customTimeBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                guard model.settings.customTimes.indices.contains(index) else {
                    return "09:00"
                }
                return model.settings.customTimes[index]
            },
            set: { newValue in
                model.update {
                    guard $0.customTimes.indices.contains(index) else { return }
                    $0.customTimes[index] = newValue
                }
            }
        )
    }
}
