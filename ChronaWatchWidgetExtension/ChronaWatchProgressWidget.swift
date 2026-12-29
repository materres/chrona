import Foundation
import SwiftUI
import WidgetKit

nonisolated enum WatchComplicationStatus: String, Sendable {
    case working
    case onBreak
    case completed
    case notStarted
    case dayOff
}

nonisolated struct ChronaWatchWidgetEntry: TimelineEntry, Sendable {
    let date: Date
    let statusKind: WatchComplicationStatus
    let statusLabel: String
    let workedMinutes: Int
    let expectedMinutes: Int
    let remainingMinutes: Int
    let progress: Double
    let expectedClockOutMinutes: Int?
    let totalBalanceMinutes: Int
    let markCount: Int

    var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    var statusSymbol: String {
        switch statusKind {
        case .working: "clock.badge.checkmark.fill"
        case .onBreak: "cup.and.saucer.fill"
        case .completed: "checkmark.circle.fill"
        case .notStarted: "sunrise.fill"
        case .dayOff: "sparkles"
        }
    }

    static func make(
        for date: Date,
        snapshot: WatchSnapshotData,
        calendar: Calendar = .current
    ) -> ChronaWatchWidgetEntry {
        let worked = snapshot.workedMinutes(at: date, calendar: calendar)
        let expected = snapshot.expectedMinutes
        let remaining = snapshot.remainingMinutes(at: date, calendar: calendar)
        let progress = snapshot.progress(at: date, calendar: calendar)
        let expectedOut = snapshot.expectedClockOutMinutes(at: date, calendar: calendar)
        let markCount = snapshot.todayPunches.count

        let (kind, label): (WatchComplicationStatus, String) = {
            if markCount == 0 && !snapshot.dayStatusLabel.isEmpty {
                return (.dayOff, snapshot.dayStatusLabel)
            }
            if expected == 0 && markCount == 0 {
                return (.dayOff, String(localized: "Day Off"))
            }
            if snapshot.isClockedIn {
                if expected > 0 && worked >= expected {
                    return (.completed, String(localized: "Goal Met"))
                }
                return (.working, String(localized: "Working"))
            }
            if snapshot.isPaused {
                if expected > 0 && worked >= expected {
                    return (.completed, String(localized: "Goal Met"))
                }
                return (.onBreak, String(localized: "Paused"))
            }
            return (.notStarted, String(localized: "Ready"))
        }()

        return ChronaWatchWidgetEntry(
            date: date,
            statusKind: kind,
            statusLabel: label,
            workedMinutes: worked,
            expectedMinutes: expected,
            remainingMinutes: remaining,
            progress: progress,
            expectedClockOutMinutes: expectedOut,
            totalBalanceMinutes: snapshot.totalBalanceMinutes,
            markCount: markCount
        )
    }

    static func sample(date: Date = Date()) -> ChronaWatchWidgetEntry {
        make(for: date, snapshot: .sample(for: date))
    }
}

nonisolated struct ChronaWatchWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChronaWatchWidgetEntry {
        .sample()
    }

    func getSnapshot(in context: Context, completion: @escaping (ChronaWatchWidgetEntry) -> Void) {
        let now = Date()
        let snapshot = WatchSnapshotStore.load(now: now)
        let entry = ChronaWatchWidgetEntry.make(for: now, snapshot: snapshot)
        if context.isPreview && entry.markCount == 0 {
            completion(.sample(date: now))
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChronaWatchWidgetEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date()
        let snapshot = WatchSnapshotStore.load(now: now, calendar: calendar)
        let current = ChronaWatchWidgetEntry.make(for: now, snapshot: snapshot, calendar: calendar)

        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)
            ?? now.addingTimeInterval(24 * 60 * 60)

        if snapshot.isClockedIn {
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

            let uniqueSorted = Array(Set(dates)).sorted()
            let entries = uniqueSorted.map { ChronaWatchWidgetEntry.make(for: $0, snapshot: snapshot, calendar: calendar) }
            let refreshDate = now.addingTimeInterval(60 * 60)
            completion(Timeline(entries: entries, policy: .after(refreshDate)))
        } else {
            let tomorrowSnapshot = WatchSnapshotStore.load(now: startOfTomorrow, calendar: calendar)
            let tomorrowEntry = ChronaWatchWidgetEntry.make(for: startOfTomorrow, snapshot: tomorrowSnapshot, calendar: calendar)
            completion(Timeline(entries: [current, tomorrowEntry], policy: .atEnd))
        }
    }
}

private extension ChronaWatchWidgetEntry {
    var statusColor: Color {
        switch statusKind {
        case .working: .appSecondaryAccent
        case .onBreak: .appWarning
        case .completed: .appPositive
        case .notStarted: .appAccent
        case .dayOff: .appDeepBlue
        }
    }
}

private struct WatchCircularComplicationView: View {
    let entry: ChronaWatchWidgetEntry

    var body: some View {
        Gauge(value: entry.clampedProgress) {
            Image(systemName: entry.statusSymbol)
                .font(.caption2)
        } currentValueLabel: {
            Text(TimeFormatter.compactClockDuration(entry.workedMinutes))
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.65)
                .lineLimit(1)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(entry.statusColor)
        .widgetAccentable()
    }
}

private struct WatchCornerComplicationView: View {
    let entry: ChronaWatchWidgetEntry

    var body: some View {
        Image(systemName: entry.statusSymbol)
            .font(.title3.weight(.semibold))
            .foregroundStyle(entry.statusColor)
            .widgetAccentable()
            .widgetLabel {
                Gauge(value: entry.clampedProgress) {
                    Text(TimeFormatter.compactClockDuration(entry.workedMinutes))
                        .monospacedDigit()
                }
                .tint(entry.statusColor)
            }
    }
}

private struct WatchInlineComplicationView: View {
    let entry: ChronaWatchWidgetEntry

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if let expectedOut = entry.expectedClockOutMinutes, entry.remainingMinutes > 0 {
                Label(
                    "\(TimeFormatter.compactClockDuration(entry.workedMinutes)) • Out ~\(TimeFormatter.clock(expectedOut))",
                    systemImage: entry.statusSymbol
                )
            }
            Label(
                TimeFormatter.compactClockDuration(entry.workedMinutes),
                systemImage: entry.statusSymbol
            )
        }
        .monospacedDigit()
    }
}

private struct WatchRectangularComplicationView: View {
    let entry: ChronaWatchWidgetEntry

    private var subtitle: String {
        if entry.statusKind == .working, let expectedOut = entry.expectedClockOutMinutes {
            return String(localized: "Out ~\(TimeFormatter.clock(expectedOut)) • \(TimeFormatter.duration(entry.remainingMinutes)) left")
        }
        if entry.statusKind == .completed {
            return String(localized: "Bank \(TimeFormatter.signedDuration(entry.totalBalanceMinutes))")
        }
        if entry.statusKind == .onBreak {
            return entry.remainingMinutes > 0
                ? String(localized: "Paused • \(TimeFormatter.duration(entry.remainingMinutes)) left")
                : String(localized: "Paused • Goal met")
        }
        if entry.statusKind == .dayOff {
            return String(localized: "Non-working day")
        }
        return entry.expectedMinutes > 0
            ? String(localized: "Goal: \(TimeFormatter.duration(entry.expectedMinutes)) • Bank \(TimeFormatter.signedDuration(entry.totalBalanceMinutes))")
            : String(localized: "Bank \(TimeFormatter.signedDuration(entry.totalBalanceMinutes))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: entry.statusSymbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(entry.statusColor)
                    .widgetAccentable()
                Text(entry.statusLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(entry.statusColor)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(TimeFormatter.compactClockDuration(entry.workedMinutes))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
            }

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Gauge(value: entry.clampedProgress) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(entry.statusColor)
            .widgetAccentable()
        }
    }
}

struct ChronaWatchProgressWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ChronaWatchWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            WatchCircularComplicationView(entry: entry)
        case .accessoryCorner:
            WatchCornerComplicationView(entry: entry)
        case .accessoryInline:
            WatchInlineComplicationView(entry: entry)
        case .accessoryRectangular:
            WatchRectangularComplicationView(entry: entry)
        default:
            WatchCircularComplicationView(entry: entry)
        }
    }
}

struct ChronaWatchProgressWidget: Widget {
    let kind: String = ChronaWidgetConstants.watchWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ChronaWatchWidgetProvider()) { entry in
            ChronaWatchProgressWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    Color.black
                }
        }
        .configurationDisplayName("Work Progress")
        .description("Track today's shift progress and expected clock-out on your Watch face and Smart Stack.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryInline,
            .accessoryRectangular
        ])
    }
}

#Preview("Circular", as: .accessoryCircular) {
    ChronaWatchProgressWidget()
} timeline: {
    ChronaWatchWidgetEntry.sample()
}

#Preview("Rectangular", as: .accessoryRectangular) {
    ChronaWatchProgressWidget()
} timeline: {
    ChronaWatchWidgetEntry.sample()
}

#Preview("Inline", as: .accessoryInline) {
    ChronaWatchProgressWidget()
} timeline: {
    ChronaWatchWidgetEntry.sample()
}
