import Foundation
import AppKit
import SwiftUI
import QingXingCore

struct BreakActivityTip: Equatable {
    let icon: String
    let title: String
    let body: String
    let tag: String

    static let all: [BreakActivityTip] = [
        BreakActivityTip(
            icon: "figure.walk",
            title: "起身走动一下",
            body: "已经坐了一会儿，站起来走一圈、活动腿脚促进血液循环。",
            tag: "微走动"
        ),
        BreakActivityTip(
            icon: "eye",
            title: "远眺放松双眼",
            body: "望向 6 米外的远处 20 秒，眨眨眼，舒缓长时间看屏的疲劳。",
            tag: "护眼"
        ),
        BreakActivityTip(
            icon: "drop.fill",
            title: "补充一杯温水",
            body: "去接口温水喝，顺便甩甩手腕、活动一下手指关节。",
            tag: "补水"
        ),
        BreakActivityTip(
            icon: "figure.cooldown",
            title: "肩颈轻柔拉伸",
            body: "自然沉肩，缓慢向两侧拉伸颈部，松开紧绷的肩背肌肉。",
            tag: "拉伸"
        ),
        BreakActivityTip(
            icon: "wind",
            title: "扩胸深呼吸",
            body: "起身挺直脊背，双手背后轻扣扩胸，做 3 次缓慢深呼吸。",
            tag: "呼吸"
        ),
        BreakActivityTip(
            icon: "figure.strengthtraining.functional",
            title: "踮脚活动脚踝",
            body: "扶着椅背原地踮脚 10 次，轻快缓解久坐带来的下肢酸胀。",
            tag: "活络"
        )
    ]

    static func tip(at index: Int) -> BreakActivityTip {
        let normalized = abs(index) % all.count
        return all[normalized]
    }
}

/// 负责在提醒时刻弹出非打断、高对比的原生毛玻璃悬浮卡片。
final class InAppReminderScheduler {
    private let presenter = ReminderAlertPresenter()
    private var timer: Timer?
    private var storedSettings: AppSettings = .defaultSettings
    private var storedSnoozeUntil: Date?
    private var tipCursor: Int = 0

    private var onSnooze: (() -> Void)?
    private var onComplete: (() -> Void)?
    private var onSkip: (() -> Void)?
    private var onSnoozeFired: (() -> Void)?

    func configure(
        onSnooze: @escaping () -> Void,
        onComplete: @escaping () -> Void,
        onSkip: @escaping () -> Void,
        onSnoozeFired: @escaping () -> Void
    ) {
        self.onSnooze = onSnooze
        self.onComplete = onComplete
        self.onSkip = onSkip
        self.onSnoozeFired = onSnoozeFired

        presenter.onSnooze = { [weak self] in
            self?.onSnooze?()
        }
        presenter.onComplete = { [weak self] in
            self?.finishReminder(self?.onComplete)
        }
        presenter.onSkip = { [weak self] in
            self?.finishReminder(self?.onSkip)
        }
    }

    func reschedule(settings: AppSettings, snoozeUntil: Date? = nil) {
        storedSettings = settings
        storedSnoozeUntil = snoozeUntil
        timer?.invalidate()
        timer = nil

        guard settings.deliveryMode.usesInAppCard,
              !settings.isEffectivelyPaused(at: Date()) else {
            presenter.hide()
            return
        }

        scheduleNext(after: Date())
    }

    func snooze(until targetDate: Date, settings: AppSettings) {
        storedSettings = settings
        storedSnoozeUntil = targetDate
        presenter.hide()

        guard settings.deliveryMode.usesInAppCard else {
            timer?.invalidate()
            timer = nil
            return
        }

        scheduleNext(after: Date())
    }

    func dismissActiveCard() {
        presenter.hide()
    }

    func showTestReminder(settings: AppSettings) {
        storedSettings = settings
        let tip = nextTip()
        presenter.show(
            theme: AppTheme(rawValue: settings.themeID) ?? .sunrise,
            tip: tip,
            snoozeMinutes: settings.snoozeMinutes,
            breakDurationSeconds: settings.breakDurationSeconds,
            soundEnabled: settings.soundEnabled,
            isTest: true
        )
    }

    private func finishReminder(_ action: (() -> Void)?) {
        action?()
        presenter.hide()
        storedSnoozeUntil = nil
        scheduleNext(after: Date())
    }

    private func nextTip() -> BreakActivityTip {
        let tip = BreakActivityTip.tip(at: tipCursor)
        tipCursor = (tipCursor + 1) % BreakActivityTip.all.count
        return tip
    }

    private func scheduleNext(after now: Date) {
        guard storedSettings.deliveryMode.usesInAppCard,
              !storedSettings.isEffectivelyPaused(at: now) else { return }

        guard let next = ReminderPlanner.effectiveNextReminder(
            now: now,
            settings: storedSettings,
            snoozeUntil: storedSnoozeUntil,
            calendar: .current
        ) else { return }

        scheduleTimer(at: next.date, kind: next.kind)
    }

    private func scheduleTimer(at date: Date, kind: ScheduledReminderKind) {
        timer?.invalidate()

        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.timer = nil
            if kind == .snooze {
                self.storedSnoozeUntil = nil
                self.onSnoozeFired?()
            }
            let tip = self.nextTip()
            let theme = AppTheme(rawValue: self.storedSettings.themeID) ?? .sunrise
            self.presenter.show(
                theme: theme,
                tip: tip,
                snoozeMinutes: self.storedSettings.snoozeMinutes,
                breakDurationSeconds: self.storedSettings.breakDurationSeconds,
                soundEnabled: self.storedSettings.soundEnabled,
                isTest: false
            )
            self.scheduleNext(after: Date())
        }

        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

/// AppKit 非激活悬浮窗口：把 SwiftUI 提醒卡片柔和显示在所有窗口之上，不抢占当前输入焦点。
final class ReminderAlertPresenter {
    var onSnooze: (() -> Void)?
    var onComplete: (() -> Void)?
    var onSkip: (() -> Void)?

    private var panel: NSPanel?
    private var escapeMonitor: Any?

    func show(
        theme: AppTheme,
        tip: BreakActivityTip,
        snoozeMinutes: Int,
        breakDurationSeconds: Int,
        soundEnabled: Bool,
        isTest: Bool = false
    ) {
        hide(animated: false)

        let autoDismissSeconds: TimeInterval = isTest ? 10 : 30

        let rootView = ReminderAlertView(
            theme: theme,
            tip: tip,
            snoozeMinutes: snoozeMinutes,
            breakDurationSeconds: max(15, breakDurationSeconds),
            autoDismissSeconds: autoDismissSeconds,
            soundEnabled: soundEnabled,
            isTest: isTest,
            onSnooze: { [weak self] in
                guard let self else { return }
                if isTest { self.hide() } else { self.onSnooze?() }
            },
            onComplete: { [weak self] in
                guard let self else { return }
                if isTest { self.hide() } else { self.onComplete?() }
            },
            onSkip: { [weak self] in
                guard let self else { return }
                if isTest { self.hide() } else { self.onSkip?() }
            },
            onDismiss: { [weak self] in
                self?.hide()
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        let size = NSSize(width: 416, height: 196)
        hostingView.frame = NSRect(origin: .zero, size: size)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = hostingView

        position(panel: panel, size: size)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            panel.animator().alphaValue = 1
        }

        if soundEnabled {
            Self.playSubtleSound(named: "Glass")
        }

        self.panel = panel
        installEscapeMonitor()
    }

    func hide() {
        hide(animated: true)
    }

    private func hide(animated: Bool) {
        removeEscapeMonitor()

        guard let panel else { return }
        self.panel = nil

        if animated {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.18
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
            })
        } else {
            panel.orderOut(nil)
        }
    }

    private func installEscapeMonitor() {
        removeEscapeMonitor()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            self?.hide()
            return nil
        }
    }

    private func removeEscapeMonitor() {
        guard let escapeMonitor else { return }
        NSEvent.removeMonitor(escapeMonitor)
        self.escapeMonitor = nil
    }

    private func position(panel: NSPanel, size: NSSize) {
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }
        let visible = screen.visibleFrame
        let margin: CGFloat = 18
        let x = visible.maxX - size.width - margin
        let y = visible.maxY - size.height - margin
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: false)
    }

    static func playSubtleSound(named name: String) {
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.volume = 0.55
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}

private enum ReminderCardPhase: Equatable {
    case prompt
    case resting
    case celebrated
}

private struct ReminderAlertView: View {
    let theme: AppTheme
    let tip: BreakActivityTip
    let snoozeMinutes: Int
    let breakDurationSeconds: Int
    let autoDismissSeconds: TimeInterval
    let soundEnabled: Bool
    let isTest: Bool
    let onSnooze: () -> Void
    let onComplete: () -> Void
    let onSkip: () -> Void
    let onDismiss: () -> Void

    @State private var appeared = false
    @State private var isHovering = false
    @State private var phase: ReminderCardPhase = .prompt
    @State private var autoDismissRemaining: TimeInterval
    @State private var breakSecondsRemaining: Int

    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @State private var breakSubTickCounter: Int = 0

    init(
        theme: AppTheme,
        tip: BreakActivityTip,
        snoozeMinutes: Int,
        breakDurationSeconds: Int,
        autoDismissSeconds: TimeInterval,
        soundEnabled: Bool,
        isTest: Bool,
        onSnooze: @escaping () -> Void,
        onComplete: @escaping () -> Void,
        onSkip: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.theme = theme
        self.tip = tip
        self.snoozeMinutes = snoozeMinutes
        self.breakDurationSeconds = breakDurationSeconds
        self.autoDismissSeconds = autoDismissSeconds
        self.soundEnabled = soundEnabled
        self.isTest = isTest
        self.onSnooze = onSnooze
        self.onComplete = onComplete
        self.onSkip = onSkip
        self.onDismiss = onDismiss
        self._autoDismissRemaining = State(initialValue: autoDismissSeconds)
        self._breakSecondsRemaining = State(initialValue: breakDurationSeconds)
    }

    var body: some View {
        ZStack {
            cardShell
        }
        .frame(width: 416, height: 196)
        .scaleEffect(appeared ? 1 : 0.94)
        .offset(y: appeared ? 0 : -8)
        .opacity(appeared ? 1 : 0)
        .onHover { hovering in
            isHovering = hovering
        }
        .onAppear {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                appeared = true
            }
        }
        .onReceive(tick) { _ in
            handleTick()
        }
    }

    private var cardShell: some View {
        VStack(spacing: 0) {
            // 顶部主题细色条
            Rectangle()
                .fill(theme.gradient)
                .frame(height: 3.5)

            Group {
                switch phase {
                case .prompt:
                    promptBody
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                case .resting:
                    restingBody
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                case .celebrated:
                    celebratedBody
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if phase == .prompt {
                autoDismissBar
            }
        }
        .frame(width: 392, height: 174)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 18, y: 8)
    }

    private var promptBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(theme.accent.opacity(0.14))
                    Image(systemName: tip.icon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(tip.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)

                        Text(isTest ? "预览" : tip.tag)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(theme.accent.opacity(0.13)))

                        Spacer(minLength: 4)

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("关闭提醒卡片")
                        .accessibilityLabel("关闭提醒")
                    }

                    Text(tip.body)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        phase = .resting
                        breakSecondsRemaining = breakDurationSeconds
                        breakSubTickCounter = 0
                    }
                } label: {
                    Label("休息 \(breakDurationLabel)", systemImage: "timer")
                }
                .buttonStyle(CardActionButtonStyle(role: .prominent, accent: theme.accent))

                Button("已完成", action: onComplete)
                    .buttonStyle(CardActionButtonStyle(role: .secondary, accent: theme.accent))

                Spacer(minLength: 0)

                Button("稍后 \(snoozeMinutes)m", action: onSnooze)
                    .buttonStyle(CardActionButtonStyle(role: .subtle, accent: theme.accent))
                    .help("延迟 \(snoozeMinutes) 分钟后再提醒")

                Button("跳过", action: onSkip)
                    .buttonStyle(CardActionButtonStyle(role: .subtle, accent: theme.accent))
            }
        }
    }

    private var restingBody: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(theme.accent.opacity(0.18), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: breakProgress)
                    .stroke(
                        theme.gradient,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.2), value: breakSecondsRemaining)

                Text(formattedBreakTime)
                    .font(.system(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .frame(width: 72, height: 72)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("正在微休息")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            phase = .prompt
                        }
                    } label: {
                        Text("返回")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text(tip.body)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                Spacer(minLength: 2)

                HStack(spacing: 8) {
                    Button("提前完成") {
                        triggerCelebrationAndComplete()
                    }
                    .buttonStyle(CardActionButtonStyle(role: .prominent, accent: theme.accent))

                    Button("稍后 \(snoozeMinutes)m", action: onSnooze)
                        .buttonStyle(CardActionButtonStyle(role: .subtle, accent: theme.accent))
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var celebratedBody: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.15))
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 4) {
                Text("休息完成，状态满格！")
                    .font(.system(size: 15, weight: .semibold))
                Text(isTest ? "预览结束，实际提醒时会自动计入今日统计。" : "已自动计入今日活动记录，继续保持好节奏。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxHeight: .infinity)
    }

    private var autoDismissBar: some View {
        GeometryReader { proxy in
            let ratio = max(0, min(1, autoDismissRemaining / max(1, autoDismissSeconds)))
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.primary.opacity(0.05))
                Rectangle()
                    .fill(isHovering ? theme.accent.opacity(0.45) : theme.accent.opacity(0.75))
                    .frame(width: proxy.size.width * ratio)
            }
        }
        .frame(height: 2.5)
    }

    private var breakProgress: CGFloat {
        guard breakDurationSeconds > 0 else { return 0 }
        return CGFloat(breakSecondsRemaining) / CGFloat(breakDurationSeconds)
    }

    private var breakDurationLabel: String {
        if breakDurationSeconds >= 60 && breakDurationSeconds % 60 == 0 {
            return "\(breakDurationSeconds / 60)m"
        }
        return "\(breakDurationSeconds)s"
    }

    private var formattedBreakTime: String {
        let mins = breakSecondsRemaining / 60
        let secs = breakSecondsRemaining % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private func handleTick() {
        switch phase {
        case .prompt:
            guard !isHovering else { return }
            autoDismissRemaining -= 0.1
            if autoDismissRemaining <= 0 {
                onDismiss()
            }
        case .resting:
            breakSubTickCounter += 1
            if breakSubTickCounter >= 10 {
                breakSubTickCounter = 0
                if breakSecondsRemaining > 1 {
                    breakSecondsRemaining -= 1
                } else {
                    breakSecondsRemaining = 0
                    triggerCelebrationAndComplete()
                }
            }
        case .celebrated:
            break
        }
    }

    private func triggerCelebrationAndComplete() {
        guard phase != .celebrated else { return }
        if soundEnabled {
            ReminderAlertPresenter.playSubtleSound(named: "Pop")
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            phase = .celebrated
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            onComplete()
        }
    }
}

private enum CardActionRole {
    case prominent
    case secondary
    case subtle
}

private struct CardActionButtonStyle: ButtonStyle {
    let role: CardActionRole
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: role == .subtle ? .medium : .semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, role == .subtle ? 9 : 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundColor(pressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: role == .secondary ? 1 : 0)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var foregroundColor: Color {
        switch role {
        case .prominent: return .white
        case .secondary: return .primary
        case .subtle: return .secondary
        }
    }

    private func backgroundColor(pressed: Bool) -> Color {
        switch role {
        case .prominent:
            return accent.opacity(pressed ? 0.82 : 1)
        case .secondary:
            return Color.primary.opacity(pressed ? 0.12 : 0.06)
        case .subtle:
            return Color.primary.opacity(pressed ? 0.10 : 0.0)
        }
    }

    private var borderColor: Color {
        role == .secondary ? Color.primary.opacity(0.08) : .clear
    }
}
