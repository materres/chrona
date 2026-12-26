import AppIntents
import Foundation
import SwiftUI
import WidgetKit

nonisolated enum WidgetStatusKind: String, Sendable {
    case working
    case onBreak
    case completed
    case notStarted
    case dayOff
}

nonisolated struct ChronaWidgetEntry: TimelineEntry, Sendable {
    let date: Date
    let statusLabel: String
    let statusKind: WidgetStatusKind
    let workedMinutes: Int
    let expectedMinutes: Int
    let remainingMinutes: Int
    let progress: Double
    let markCount: Int
    let isClockedIn: Bool
    let expectedClockOutMinutes: Int?
    let lastPunchMinutes: Int?
    let balanceMinutes: Int
    let toleranceApplied: Bool
    let nextAction: PunchSlotInfo

    static func make(
        for date: Date,
        payload: PersistedPayload?,
        calendar: Calendar = .current
    ) -> ChronaWidgetEntry {
        let todayKey = DateKey.string(from: date, calendar: calendar)
        let schedule = payload?.schedule ?? .defaultCLT8x40
        var workEntry = payload?.entries.first(where: { $0.dateKey == todayKey }) ?? WorkEntry(dateKey: todayKey)
        if workEntry.punches.isEmpty && workEntry.status == .normal,
           let period = payload?.timeOffPeriods.first(where: { $0.contains(dateKey: todayKey) }) {
            workEntry.status = period.kind.dayStatus
        }
        let refMinutes = TimeFormatter.minutes(from: date, calendar: calendar)

        let eval = CLTRulesEngine.evaluate(
            entry: workEntry,
            schedule: schedule,
            previousEntry: nil,
            referenceMinutes: refMinutes,
            calendar: calendar
        )

        let progress: Double = {
            guard eval.expectedMinutes > 0 else {
                return eval.workedMinutes > 0 ? 1.0 : 0.0
            }
            return Double(eval.workedMinutes) / Double(eval.expectedMinutes)
        }()

        let remaining = max(0, eval.expectedMinutes - eval.workedMinutes)
        let markCount = workEntry.sortedPunches.count
        let lastPunchMinutes = workEntry.sortedPunches.last?.minutesFromMidnight
        let isClockedIn = workEntry.isClockedInNow

        let (statusKind, statusLabel): (WidgetStatusKind, String) = {
            if workEntry.status != .normal {
                return (.dayOff, workEntry.status.title)
            }
            if eval.expectedMinutes == 0 && markCount == 0 {
                return (.dayOff, String(localized: "Day Off"))
            }
            if isClockedIn {
                if eval.expectedMinutes > 0 && eval.workedMinutes >= eval.expectedMinutes {
                    return (.completed, String(localized: "Goal Met"))
                }
                return (.working, String(localized: "Working"))
            }
            if workEntry.isOnBreakNow {
                if eval.expectedMinutes > 0 && eval.workedMinutes >= eval.expectedMinutes {
                    return (.completed, String(localized: "Goal Met"))
                }
                return (.onBreak, markCount >= 4 ? String(localized: "Paused") : String(localized: "On Break"))
            }
            return (.notStarted, String(localized: "Not Started"))
        }()

        return ChronaWidgetEntry(
            date: date,
            statusLabel: statusLabel,
            statusKind: statusKind,
            workedMinutes: eval.workedMinutes,
            expectedMinutes: eval.expectedMinutes,
            remainingMinutes: remaining,
            progress: progress,
            markCount: markCount,
            isClockedIn: isClockedIn,
            expectedClockOutMinutes: eval.expectedClockOutMinutes,
            lastPunchMinutes: lastPunchMinutes,
            balanceMinutes: eval.balanceMinutes,
            toleranceApplied: eval.toleranceApplied,
            nextAction: workEntry.nextPunchSlot
        )
    }

    static func sample(date: Date = Date()) -> ChronaWidgetEntry {
        ChronaWidgetEntry(
            date: date,
            statusLabel: String(localized: "Working"),
            statusKind: .working,
            workedMinutes: 308,
            expectedMinutes: 480,
            remainingMinutes: 172,
            progress: 308.0 / 480.0,
            markCount: 3,
            isClockedIn: true,
            expectedClockOutMinutes: 18 * 60 + 4,
            lastPunchMinutes: 13 * 60 + 4,
            balanceMinutes: 0,
            toleranceApplied: false,
            nextAction: PunchSlotInfo.nextAction(afterCount: 3)
        )
    }
}

nonisolated struct ChronaWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChronaWidgetEntry {
        .sample()
    }

    func getSnapshot(in context: Context, completion: @escaping (ChronaWidgetEntry) -> Void) {
        let now = Date()
        let payload = SharedPersistence.load()
        let entry = ChronaWidgetEntry.make(for: now, payload: payload)
        if context.isPreview && entry.markCount == 0 {
            completion(.sample(date: now))
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChronaWidgetEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date()
        let payload = SharedPersistence.load()
        let current = ChronaWidgetEntry.make(for: now, payload: payload, calendar: calendar)

        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)
            ?? now.addingTimeInterval(24 * 60 * 60)

        if current.isClockedIn {
            var dates: [Date] = [now]

            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
            let currentMinuteStart = calendar.date(from: comps) ?? now

            for offset in 1...60 {
                if let tick = calendar.date(byAdding: .minute, value: offset, to: currentMinuteStart),
                   tick < startOfTomorrow {
                    dates.append(tick)
                }
            }

            for offset in stride(from: 65, through: 180, by: 5) {
                if let tick = calendar.date(byAdding: .minute, value: offset, to: currentMinuteStart),
                   tick < startOfTomorrow {
                    dates.append(tick)
                }
            }

            if current.remainingMinutes > 0 && current.remainingMinutes <= 12 * 60,
               let goalDate = calendar.date(byAdding: .minute, value: current.remainingMinutes, to: currentMinuteStart),
               goalDate > now && goalDate < startOfTomorrow {
                dates.append(goalDate)
            }

            dates.append(startOfTomorrow)

            let uniqueSortedDates = Array(Set(dates)).sorted()
            let entries = uniqueSortedDates.map { ChronaWidgetEntry.make(for: $0, payload: payload, calendar: calendar) }
            let refreshDate = now.addingTimeInterval(60 * 60)
            completion(Timeline(entries: entries, policy: .after(refreshDate)))
        } else {
            let tomorrowEntry = ChronaWidgetEntry.make(for: startOfTomorrow, payload: payload, calendar: calendar)
            completion(Timeline(entries: [current, tomorrowEntry], policy: .atEnd))
        }
    }
}

private struct WidgetProgressRing<CenterContent: View>: View {
    let progress: Double
    let statusKind: WidgetStatusKind
    let lineWidth: CGFloat
    @ViewBuilder let centerContent: () -> CenterContent

    private var clamped: Double {
        min(max(progress, 0), 1)
    }

    private var baseTint: Color {
        switch statusKind {
        case .working: .appAccent
        case .onBreak: .appWarning
        case .completed: .appPositive
        case .notStarted: .secondary
        case .dayOff: .appDeepBlue
        }
    }

    private var gradientColors: [Color] {
        switch statusKind {
        case .working:
            [.appAccent, .appSecondaryAccent]
        case .onBreak:
            [.appWarning.opacity(0.75), .appWarning]
        case .completed:
            [.appSecondaryAccent, .appPositive]
        case .notStarted:
            [.secondary.opacity(0.45), .secondary.opacity(0.65)]
        case .dayOff:
            [.appDeepBlue.opacity(0.65), .appDeepBlue]
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(baseTint.opacity(0.18), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            if clamped > 0 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(
                            colors: gradientColors,
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * max(clamped, 0.01))
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }

            centerContent()
        }
    }
}

private extension ChronaWidgetEntry {
    var statusColor: Color {
        switch statusKind {
        case .working: .appAccent
        case .onBreak: .appWarning
        case .completed: .appPositive
        case .notStarted: .secondary
        case .dayOff: .appDeepBlue
        }
    }

    var percentText: String {
        "\(Int((min(max(progress, 0), 9.99) * 100).rounded()))%"
    }

    var targetLabel: String {
        expectedMinutes > 0 ? String(localized: "of \(TimeFormatter.duration(expectedMinutes))") : String(localized: "Day off")
    }

    var punchButtonTint: Color {
        if nextAction.isClockIn {
            return nextAction.index == 0
                ? Color(red: 0.114, green: 0.510, blue: 0.780) // Rich Cerulean
                : Color(red: 0.075, green: 0.545, blue: 0.565) // Rich Aqua-Teal
        } else {
            return nextAction.index == 1
                ? Color(red: 0.788, green: 0.416, blue: 0.016) // Rich Amber
                : Color(red: 0.208, green: 0.369, blue: 0.588) // Rich Deep Blue
        }
    }

    var compactPunchTitle: String {
        switch nextAction.index {
        case 0: return String(localized: "Clock In")
        case 1: return String(localized: "Break / Out")
        case 2: return String(localized: "Resume Work")
        case 3: return String(localized: "Clock Out")
        default: return nextAction.title
        }
    }
}

private struct SmallWorkProgressView: View {
    let entry: ChronaWidgetEntry

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Circle()
                    .fill(entry.statusColor)
                    .frame(width: 6, height: 6)
                Text(entry.statusLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(entry.statusColor)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(entry.percentText)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .invalidatableContent()

            Spacer(minLength: 0)

            WidgetProgressRing(
                progress: entry.progress,
                statusKind: entry.statusKind,
                lineWidth: 9
            ) {
                VStack(spacing: 1) {
                    Text(TimeFormatter.compactClockDuration(entry.workedMinutes))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                    Text(entry.targetLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .invalidatableContent()
            }
            .frame(width: 88, height: 88)

            Spacer(minLength: 0)

            Text(footerText)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .invalidatableContent()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var footerText: String {
        if entry.isClockedIn, let expectedOut = entry.expectedClockOutMinutes {
            if entry.remainingMinutes == 0 && entry.expectedMinutes > 0 {
                return String(localized: "Goal reached • \(entry.markCount) marks")
            }
            return String(localized: "Out ~\(TimeFormatter.clock(expectedOut))")
        }
        if entry.statusKind == .onBreak {
            return String(localized: "\(entry.markCount) marks • Paused")
        }
        if entry.statusKind == .completed {
            if entry.toleranceApplied {
                return String(localized: "±00:00 • \(entry.markCount) marks")
            }
            return String(localized: "\(TimeFormatter.signedDuration(entry.balanceMinutes)) • \(entry.markCount) marks")
        }
        if entry.statusKind == .dayOff {
            return String(localized: "Non-working day")
        }
        return entry.expectedMinutes > 0 ? String(localized: "Target \(TimeFormatter.duration(entry.expectedMinutes))") : String(localized: "No marks yet")
    }
}

private struct MediumWorkProgressView: View {
    let entry: ChronaWidgetEntry

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 4) {
                WidgetProgressRing(
                    progress: entry.progress,
                    statusKind: entry.statusKind,
                    lineWidth: 10
                ) {
                    VStack(spacing: 1) {
                        Text(TimeFormatter.compactClockDuration(entry.workedMinutes))
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                        Text(entry.percentText)
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(entry.statusColor)
                    }
                    .invalidatableContent()
                }
                .frame(width: 96, height: 96)

                Text(entry.targetLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(entry.statusColor)
                            .frame(width: 7, height: 7)
                        Text(entry.statusLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(entry.statusColor)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(entry.statusColor.opacity(0.14)))

                    Spacer(minLength: 4)

                    Text("\(entry.markCount) marks")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .invalidatableContent()

                VStack(alignment: .leading, spacing: 2) {
                    Text(detailTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(detailSubtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .invalidatableContent()

                Spacer(minLength: 0)

                Button(intent: PunchTimeMarkIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: entry.nextAction.symbolName)
                            .font(.caption.weight(.bold))
                        Text(entry.compactPunchTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .opacity(0.92)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(entry.punchButtonTint)
                    )
                }
                .buttonStyle(.plain)
                .invalidatableContent()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
    }

    private var detailTitle: String {
        if entry.isClockedIn, let expectedOut = entry.expectedClockOutMinutes {
            if entry.remainingMinutes == 0 && entry.expectedMinutes > 0 {
                return String(localized: "Goal complete")
            }
            return String(localized: "Out ~\(TimeFormatter.clock(expectedOut))")
        }
        if entry.statusKind == .completed {
            if entry.toleranceApplied {
                return String(localized: "Balance ±00:00")
            }
            return String(localized: "Balance \(TimeFormatter.signedDuration(entry.balanceMinutes))")
        }
        if let lastPunch = entry.lastPunchMinutes {
            return String(localized: "Last mark \(TimeFormatter.clock(lastPunch))")
        }
        return entry.expectedMinutes > 0 ? String(localized: "Target \(TimeFormatter.duration(entry.expectedMinutes))") : String(localized: "Day off")
    }

    private var detailSubtitle: String {
        if entry.isClockedIn {
            if entry.remainingMinutes > 0 {
                return String(localized: "\(TimeFormatter.duration(entry.remainingMinutes)) remaining today")
            }
            return String(localized: "Ready to clock out")
        }
        if entry.statusKind == .onBreak {
            return entry.remainingMinutes > 0
                ? String(localized: "On break • \(TimeFormatter.duration(entry.remainingMinutes)) left")
                : String(localized: "On break • Goal reached")
        }
        if entry.statusKind == .completed {
            return entry.toleranceApplied ? String(localized: "Art. 58 CLT tolerance") : String(localized: "Daily target reached")
        }
        if let lastPunch = entry.lastPunchMinutes {
            return String(localized: "Recorded at \(TimeFormatter.clock(lastPunch))")
        }
        return String(localized: "Tap below to register mark")
    }
}

struct ChronaWorkProgressWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ChronaWidgetEntry

    var body: some View {
        switch family {
        case .systemMedium:
            MediumWorkProgressView(entry: entry)
        default:
            SmallWorkProgressView(entry: entry)
        }
    }
}

struct ChronaWorkProgressWidget: Widget {
    let kind: String = ChronaWidgetConstants.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ChronaWidgetProvider()) { entry in
            ChronaWorkProgressWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [
                            Color.appCanvasBackground,
                            Color.appIceTint.opacity(0.38)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
        }
        .configurationDisplayName("Work Progress")
        .description("Track today's work progress and quickly register a time mark from the medium widget.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#Preview("Small - Working", as: .systemSmall) {
    ChronaWorkProgressWidget()
} timeline: {
    ChronaWidgetEntry.sample()
}

#Preview("Medium - Working", as: .systemMedium) {
    ChronaWorkProgressWidget()
} timeline: {
    ChronaWidgetEntry.sample()
}

#Preview("Medium - pt-BR", as: .systemMedium) {
    ChronaWorkProgressWidget()
} timeline: {
    ChronaWidgetEntry.sample()
}

#Preview("Medium - Goal Met", as: .systemMedium) {
    ChronaWorkProgressWidget()
} timeline: {
    ChronaWidgetEntry(
        date: .now,
        statusLabel: String(localized: "Goal Met"),
        statusKind: .completed,
        workedMinutes: 492,
        expectedMinutes: 480,
        remainingMinutes: 0,
        progress: 492.0 / 480.0,
        markCount: 4,
        isClockedIn: false,
        expectedClockOutMinutes: nil,
        lastPunchMinutes: 18 * 60 + 12,
        balanceMinutes: 12,
        toleranceApplied: false,
        nextAction: PunchSlotInfo.nextAction(afterCount: 4)
    )
}
