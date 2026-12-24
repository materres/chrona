import Foundation

enum CLTNoticeSeverity: String, Sendable {
    case info
    case warning
    case critical
}

struct CLTNotice: Identifiable, Equatable, Sendable {
    var id: String { "\(article)-\(title)" }
    let article: String
    let title: String
    let detail: String
    let severity: CLTNoticeSeverity
}

enum TimeFormatter {
    static func clock(_ totalMinutes: Int) -> String {
        let normalized = ((totalMinutes % 1440) + 1440) % 1440
        let hours = normalized / 60
        let minutes = normalized % 60
        return String(format: "%02d:%02d", hours, minutes)
    }

    static func duration(_ totalMinutes: Int) -> String {
        let absMin = abs(totalMinutes)
        let hours = absMin / 60
        let minutes = absMin % 60
        if hours == 0 {
            return "\(minutes)m"
        } else if minutes == 0 {
            return "\(hours)h"
        }
        return String(format: "%dh %02dm", hours, minutes)
    }

    static func compactClockDuration(_ totalMinutes: Int) -> String {
        let absMin = abs(totalMinutes)
        let hours = absMin / 60
        let minutes = absMin % 60
        return String(format: "%02d:%02d", hours, minutes)
    }

    static func signedDuration(_ totalMinutes: Int) -> String {
        if totalMinutes == 0 { return "00:00" }
        let sign = totalMinutes > 0 ? "+" : "-"
        return "\(sign)\(compactClockDuration(abs(totalMinutes)))"
    }

    static func minutes(from date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    static func date(fromMinutes minutes: Int, on baseDate: Date = Date(), calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: baseDate)
        return calendar.date(byAdding: .minute, value: minutes, to: startOfDay) ?? startOfDay
    }
}

struct DailyEvaluation: Equatable, Sendable {
    let dateKey: String
    let date: Date
    let status: DayStatus
    let workedMinutes: Int
    let breakMinutes: Int
    let longestBreakMinutes: Int
    let breakCount: Int
    let expectedMinutes: Int
    let rawDeltaMinutes: Int
    let balanceMinutes: Int
    let toleranceApplied: Bool
    let overtime50Minutes: Int
    let overtime100Minutes: Int
    let deficitMinutes: Int
    let nightClockMinutes: Int
    let nightReducedBonusMinutes: Int
    let isSundayOrHoliday: Bool
    let isComplete: Bool
    let expectedClockOutMinutes: Int?
    let notices: [CLTNotice]

    var hasWarnings: Bool {
        notices.contains { $0.severity == .warning || $0.severity == .critical }
    }
}

struct BalanceSummary: Equatable, Sendable {
    let totalBalanceMinutes: Int
    let totalWorkedMinutes: Int
    let totalExpectedMinutes: Int
    let overtime50Minutes: Int
    let overtime100Minutes: Int
    let deficitMinutes: Int
    let toleranceAbsorbedDays: Int
    let nightClockMinutes: Int
    let nightReducedBonusMinutes: Int
    let alertDaysCount: Int
    let daysCount: Int

    static let empty = BalanceSummary(
        totalBalanceMinutes: 0,
        totalWorkedMinutes: 0,
        totalExpectedMinutes: 0,
        overtime50Minutes: 0,
        overtime100Minutes: 0,
        deficitMinutes: 0,
        toleranceAbsorbedDays: 0,
        nightClockMinutes: 0,
        nightReducedBonusMinutes: 0,
        alertDaysCount: 0,
        daysCount: 0
    )
}

enum CLTRulesEngine {
    static let maxPunchTolerance = 5
    static let maxDailyTolerance = 10
    static let maxDailyOvertimeMinutes = 120
    static let minInterjornadaMinutes = 11 * 60
    /// Night hour is 52m30s (3150s) instead of 60m (3600s) -> factor = 8/7 (~1.142857)
    static let nightHourReductionBonusRatio = (60.0 / 52.5) - 1.0

    static func evaluate(
        entry: WorkEntry,
        schedule: WorkSchedule,
        previousEntry: WorkEntry? = nil,
        referenceMinutes: Int? = nil,
        calendar: Calendar = .current
    ) -> DailyEvaluation {
        let date = entry.date
        let weekday = calendar.component(.weekday, from: date)
        let scheduleWindow = schedule.window(forWeekday: weekday)
        let isSunday = weekday == 1
        let isSundayOrHoliday = isSunday || entry.status == .holiday

        let scheduledExpected = scheduleWindow?.netMinutes ?? 0
        let expectedMinutes = entry.status.excusesExpectedHours ? 0 : scheduledExpected

        let sorted = entry.sortedPunches
        let isComplete = entry.isComplete

        // Pair consecutive punches into worked intervals (supports 2, 4, 6, 8, ... marks).
        // If there is an odd count of marks, the final open interval runs until referenceMinutes (if provided).
        var workedIntervals: [(Int, Int)] = []
        var closedWorkedMinutes = 0

        var idx = 0
        while idx < sorted.count {
            let start = sorted[idx].minutesFromMidnight
            if idx + 1 < sorted.count {
                let end = sorted[idx + 1].minutesFromMidnight
                if end > start {
                    workedIntervals.append((start, end))
                    closedWorkedMinutes += (end - start)
                }
            } else if let ref = referenceMinutes, ref > start {
                workedIntervals.append((start, ref))
            }
            idx += 2
        }

        // Gaps between closed work intervals represent breaks.
        var breakDurations: [Int] = []
        var gapIdx = 1
        while gapIdx + 1 < sorted.count {
            let breakStart = sorted[gapIdx].minutesFromMidnight
            let breakEnd = sorted[gapIdx + 1].minutesFromMidnight
            if breakEnd > breakStart {
                breakDurations.append(breakEnd - breakStart)
            }
            gapIdx += 2
        }

        // If the day is actively on a break today (even count >= 2, live timer active), include live break?
        // We compute break total from closed gaps so completed totals remain exact.
        let totalBreakMinutes = breakDurations.reduce(0, +)
        let longestBreakMinutes = breakDurations.max() ?? 0
        let workedMinutes = workedIntervals.reduce(0) { $0 + max(0, $1.1 - $1.0) }

        // Art. 73 CLT night work (22:00 - 05:00) across all worked intervals.
        let nightClockMinutes = schedule.trackNightShift ? computeNightMinutes(in: workedIntervals) : 0
        let nightReducedBonusMinutes = Int((Double(nightClockMinutes) * nightHourReductionBonusRatio).rounded())

        var notices: [CLTNotice] = []

        // Calculate raw delta & tolerance only when the day is complete (all marks paired or excused status).
        let rawDelta: Int = isComplete ? (workedMinutes - expectedMinutes) : 0
        var balanceMinutes = rawDelta
        var toleranceApplied = false

        if isComplete && schedule.useCLTTolerance && !isSundayOrHoliday {
            if let window = scheduleWindow, sorted.count == 4,
               let schedBS = window.breakStartMinutes, let schedBE = window.breakEndMinutes {
                let deviations = [
                    abs(sorted[0].minutesFromMidnight - window.startMinutes),
                    abs(sorted[1].minutesFromMidnight - schedBS),
                    abs(sorted[2].minutesFromMidnight - schedBE),
                    abs(sorted[3].minutesFromMidnight - window.endMinutes)
                ]
                let maxSingle = deviations.max() ?? 0
                let totalDeviation = deviations.reduce(0, +)

                if rawDelta != 0 && maxSingle <= maxPunchTolerance && totalDeviation <= maxDailyTolerance {
                    balanceMinutes = 0
                    toleranceApplied = true
                    notices.append(
                        CLTNotice(
                            article: "Art. 58 § 1º CLT",
                            title: "Within tolerance window",
                            detail: "Punch variation (\(TimeFormatter.duration(abs(rawDelta)))) stays within 5 min/punch and 10 min/day.",
                            severity: .info
                        )
                    )
                }
            } else if rawDelta != 0 && abs(rawDelta) <= maxDailyTolerance && entry.status == .normal {
                balanceMinutes = 0
                toleranceApplied = true
                notices.append(
                    CLTNotice(
                        article: "Art. 58 § 1º CLT",
                        title: "Within 10 min daily tolerance",
                        detail: "Variation of \(TimeFormatter.duration(abs(rawDelta))) is disregarded by CLT rules.",
                        severity: .info
                    )
                )
            }
        }

        // Art. 71 CLT intrajornada break check (must have a continuous break meeting the minimum).
        if isComplete && entry.status == .normal && workedMinutes > 4 * 60 {
            let minBreak = WorkSchedule.minimumRequiredBreakMinutes(forWorkedMinutes: workedMinutes)
            if longestBreakMinutes < minBreak {
                let extra = breakDurations.count > 1
                    ? " (longest continuous: \(TimeFormatter.duration(longestBreakMinutes)), total: \(TimeFormatter.duration(totalBreakMinutes)))"
                    : ""
                notices.append(
                    CLTNotice(
                        article: "Art. 71 CLT",
                        title: "Insufficient break time",
                        detail: "Worked \(TimeFormatter.duration(workedMinutes)) with \(TimeFormatter.duration(longestBreakMinutes)) continuous break\(extra); minimum is \(TimeFormatter.duration(minBreak)).",
                        severity: .warning
                    )
                )
            }
        }

        // Art. 59 CLT daily overtime limit (2h)
        let overtimeMinutes = max(0, balanceMinutes)
        if isComplete && !isSundayOrHoliday && overtimeMinutes > maxDailyOvertimeMinutes {
            notices.append(
                CLTNotice(
                    article: "Art. 59 CLT",
                    title: "Overtime exceeded 2h limit",
                    detail: "Daily overtime of \(TimeFormatter.duration(overtimeMinutes)) surpasses the standard 2h CLT cap.",
                    severity: .critical
                )
            )
        }

        // Art. 66 CLT interjornada (11h minimum rest between consecutive days)
        if let prev = previousEntry,
           let prevOut = prev.lastClockOutMinutes,
           let currIn = entry.firstClockInMinutes {
            let dayDiff = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: prev.date),
                to: calendar.startOfDay(for: date)
            ).day ?? 1

            if dayDiff == 1 {
                let restMinutes = (1440 - prevOut) + currIn
                if restMinutes < minInterjornadaMinutes {
                    notices.append(
                        CLTNotice(
                            article: "Art. 66 CLT",
                            title: "Rest below 11 hours",
                            detail: "Only \(TimeFormatter.duration(restMinutes)) elapsed between yesterday's clock-out (\(TimeFormatter.clock(prevOut))) and today's clock-in (\(TimeFormatter.clock(currIn))).",
                            severity: .critical
                        )
                    )
                }
            }
        }

        // Art. 73 CLT night shift info
        if nightClockMinutes > 0 {
            notices.append(
                CLTNotice(
                    article: "Art. 73 CLT",
                    title: "Night shift hours detected",
                    detail: "\(TimeFormatter.duration(nightClockMinutes)) between 22:00–05:00 (+\(TimeFormatter.duration(nightReducedBonusMinutes)) reduced-hour credit).",
                    severity: .info
                )
            )
        }

        // Notice if odd number of marks on a past day (missing paired clock-out).
        if !isComplete && referenceMinutes == nil && !sorted.isEmpty {
            notices.append(
                CLTNotice(
                    article: "Incomplete Marks",
                    title: "Unpaired time mark",
                    detail: "\(sorted.count) marks recorded. Add a closing mark to calculate the day's balance.",
                    severity: .warning
                )
            )
        }

        // Expected clock-out time when actively clocked in (odd punch count).
        let expectedClockOutMinutes: Int? = {
            guard !isComplete, sorted.count % 2 == 1, let openStart = sorted.last?.minutesFromMidnight, expectedMinutes > 0 else {
                return nil
            }
            let remainingWork = max(0, expectedMinutes - closedWorkedMinutes)
            let plannedBreak = scheduleWindow?.breakMinutes ?? 0
            let remainingPlannedBreak = max(0, plannedBreak - totalBreakMinutes)
            return openStart + remainingWork + remainingPlannedBreak
        }()

        let overtime50 = (isComplete && !isSundayOrHoliday) ? max(0, balanceMinutes) : 0
        let overtime100 = (isComplete && isSundayOrHoliday) ? max(0, balanceMinutes) : 0
        let deficit = isComplete ? max(0, -balanceMinutes) : 0

        return DailyEvaluation(
            dateKey: entry.dateKey,
            date: date,
            status: entry.status,
            workedMinutes: workedMinutes,
            breakMinutes: totalBreakMinutes,
            longestBreakMinutes: longestBreakMinutes,
            breakCount: breakDurations.count,
            expectedMinutes: expectedMinutes,
            rawDeltaMinutes: rawDelta,
            balanceMinutes: balanceMinutes,
            toleranceApplied: toleranceApplied,
            overtime50Minutes: overtime50,
            overtime100Minutes: overtime100,
            deficitMinutes: deficit,
            nightClockMinutes: nightClockMinutes,
            nightReducedBonusMinutes: nightReducedBonusMinutes,
            isSundayOrHoliday: isSundayOrHoliday,
            isComplete: isComplete,
            expectedClockOutMinutes: expectedClockOutMinutes,
            notices: notices
        )
    }

    static func summarize(evaluations: [DailyEvaluation]) -> BalanceSummary {
        let completed = evaluations.filter(\.isComplete)
        guard !completed.isEmpty else { return .empty }

        return BalanceSummary(
            totalBalanceMinutes: completed.reduce(0) { $0 + $1.balanceMinutes },
            totalWorkedMinutes: completed.reduce(0) { $0 + $1.workedMinutes },
            totalExpectedMinutes: completed.reduce(0) { $0 + $1.expectedMinutes },
            overtime50Minutes: completed.reduce(0) { $0 + $1.overtime50Minutes },
            overtime100Minutes: completed.reduce(0) { $0 + $1.overtime100Minutes },
            deficitMinutes: completed.reduce(0) { $0 + $1.deficitMinutes },
            toleranceAbsorbedDays: completed.filter(\.toleranceApplied).count,
            nightClockMinutes: completed.reduce(0) { $0 + $1.nightClockMinutes },
            nightReducedBonusMinutes: completed.reduce(0) { $0 + $1.nightReducedBonusMinutes },
            alertDaysCount: completed.filter(\.hasWarnings).count,
            daysCount: completed.count
        )
    }

    private static func computeNightMinutes(in intervals: [(Int, Int)]) -> Int {
        // Night windows in minutes relative to the day: 00:00–05:00 and 22:00–29:00
        let nightWindows: [(Int, Int)] = [(0, 300), (1320, 1740)]
        var total = 0
        for interval in intervals {
            for window in nightWindows {
                let start = max(interval.0, window.0)
                let end = min(interval.1, window.1)
                if end > start {
                    total += (end - start)
                }
            }
        }
        return total
    }
}
