import SwiftUI

struct HabitFeedbackView: View {
    @ObservedObject var model: AppModel
    @State private var showClearConfirmation = false
    @State private var hoveredIndex: Int?

    private var theme: AppTheme { model.activeTheme }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            summaryRow

            HStack {
                legendRow
                Spacer()
                detailCaption
            }

            if hasActivity {
                trendChart
            } else {
                emptyState
            }

            HStack {
                Text("累计完成 \(model.totalCompletedAllTime) 次起身活动")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                Button(role: .destructive) {
                    showClearConfirmation = true
                } label: {
                    Label("清除历史统计", systemImage: "trash")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.totalCompletedAllTime == 0 && model.reminderHistory.totalSkipped == 0)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
        .alert("清除统计？", isPresented: $showClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                model.clearReminderHistory()
            }
        } message: {
            Text("将删除所有历史完成与跳过记录，无法恢复。")
        }
    }

    private var summaryRow: some View {
        HStack(spacing: 10) {
            HabitStatCard(
                value: "\(model.currentCompletedStreak) 天",
                label: "连续坚持",
                color: theme.accent
            )
            HabitStatCard(
                value: weeklyRateText,
                label: "近 7 天完成率",
                color: .green
            )
            HabitStatCard(
                value: "\(model.weeklyCompletedCount) / \(model.weeklySkippedCount)",
                label: "完成 / 跳过",
                color: .orange
            )
        }
    }

    private var legendRow: some View {
        HStack(spacing: 12) {
            legendItem(color: theme.accent, label: "已完成")
            legendItem(color: .orange.opacity(0.65), label: "已跳过")
        }
    }

    @ViewBuilder
    private var detailCaption: some View {
        let stats = model.recentSevenDayStats
        if let hoveredIndex, stats.indices.contains(hoveredIndex) {
            let stat = stats[hoveredIndex]
            Text("\(Self.monthDayLabel(from: stat.date)) · 完成 \(stat.completed) · 跳过 \(stat.skipped)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.primary)
        } else {
            Text("悬停柱状图查看单日明细")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.secondary)
            Text("暂无近 7 天记录")
                .font(.system(size: 13, weight: .semibold))
            Text("完成一次提醒或在菜单栏点击「起身打卡」，趋势图会自动更新")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
    }

    private var trendChart: some View {
        let stats = model.recentSevenDayStats
        let maxValue = max(1, stats.map(\.total).max() ?? 1)
        let calendar = Calendar.current

        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(stats.enumerated()), id: \.offset) { index, stat in
                let isToday = calendar.isDateInToday(stat.date)
                let isHovered = hoveredIndex == index

                VStack(spacing: 6) {
                    Text("\(stat.total)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(stat.total > 0 ? (isHovered || isToday ? theme.accent : Color.secondary) : Color.clear)
                        .frame(height: 13)

                    stackedBar(stat: stat, maxValue: maxValue, isHovered: isHovered)
                        .frame(height: 82, alignment: .bottom)

                    Text(isToday ? "今天" : Self.weekdayLabel(from: stat.date))
                        .font(.system(size: 10.5, weight: isToday ? .semibold : .medium))
                        .foregroundStyle(isToday ? theme.accent : .secondary)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isHovered ? Color.primary.opacity(0.06) : (isToday ? theme.accent.opacity(0.07) : Color.clear))
                )
                .onHover { hovering in
                    hoveredIndex = hovering ? index : (hoveredIndex == index ? nil : hoveredIndex)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Self.monthDayLabel(from: stat.date)) 完成 \(stat.completed) 跳过 \(stat.skipped)")
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .animation(.easeInOut(duration: 0.22), value: model.weeklyCompletedCount)
        .animation(.easeInOut(duration: 0.22), value: model.weeklySkippedCount)
    }

    @ViewBuilder
    private func stackedBar(stat: DailyReminderStat, maxValue: Int, isHovered: Bool) -> some View {
        if stat.total == 0 {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .frame(width: 18, height: 5)
        } else {
            let maxBarHeight: CGFloat = 76
            let totalHeight = max(10, maxBarHeight * CGFloat(stat.total) / CGFloat(maxValue))
            let skippedHeight = stat.skipped > 0
                ? max(4, totalHeight * CGFloat(stat.skipped) / CGFloat(stat.total))
                : 0
            let completedHeight = stat.completed > 0
                ? max(4, totalHeight - skippedHeight)
                : 0

            VStack(spacing: stat.completed > 0 && stat.skipped > 0 ? 1.5 : 0) {
                if stat.skipped > 0 {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.orange.opacity(isHovered ? 0.85 : 0.65))
                        .frame(width: 18, height: skippedHeight)
                }
                if stat.completed > 0 {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(theme.accent.opacity(isHovered ? 1 : 0.88))
                        .frame(width: 18, height: completedHeight)
                }
            }
        }
    }

    private var hasActivity: Bool {
        model.weeklyCompletedCount + model.weeklySkippedCount > 0
    }

    private var weeklyRateText: String {
        guard let rate = model.weeklyCompletionRate else { return "--" }
        return "\(Int((rate * 100).rounded()))%"
    }

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE"
        return formatter
    }()

    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    private static func weekdayLabel(from date: Date) -> String {
        weekdayFormatter.string(from: date)
    }

    private static func monthDayLabel(from date: Date) -> String {
        monthDayFormatter.string(from: date)
    }
}

private struct HabitStatCard: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: UIConstants.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}
