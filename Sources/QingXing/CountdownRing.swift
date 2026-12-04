import SwiftUI

/// 倒计时圆环：表示距离下一次提醒的剩余时间占比。
struct CountdownRing: View {
    let nextDate: Date
    let previousDate: Date?
    let intervalSeconds: TimeInterval
    let now: Date
    let theme: AppTheme
    var symbolName: String = "hourglass"

    var body: some View {
        ZStack {
            Circle()
                .fill(theme.accent.opacity(0.10))

            Circle()
                .stroke(theme.accent.opacity(0.22), lineWidth: 5.5)

            Circle()
                .trim(from: 0, to: visibleFraction)
                .stroke(
                    theme.gradient,
                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.35), value: visibleFraction)

            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.accent)
        }
        .frame(width: 46, height: 46)
    }

    private var visibleFraction: CGFloat {
        let value = remainingFraction
        return value <= 0 ? 0 : max(0.03, value)
    }

    private var remainingFraction: CGFloat {
        let remaining = max(0, nextDate.timeIntervalSince(now))
        let total = totalSpan
        guard total > 0 else { return 0 }
        return CGFloat(min(1, max(0, remaining / total)))
    }

    private var totalSpan: TimeInterval {
        if let previousDate, previousDate < nextDate {
            return nextDate.timeIntervalSince(previousDate)
        }
        return max(60, intervalSeconds)
    }
}
