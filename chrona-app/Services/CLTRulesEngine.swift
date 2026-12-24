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

        let clockIn = entry.punch(of: .clockIn)?.minutesFromMidnight
        let breakStart = entry.punch(of: .breakStart)?.minutesFromMidnight
        let breakEnd = entry.punch(of: .breakEnd)?.minutesFromMidnight
        let clockOut = entry.punch(of: .clockOut)?.minutesFromMidnight

        // Determine actual break & worked intervals (supports live in-progress calculation when referenceMinutes is provided).
        let liveEnd = clockOut ?? referenceMinutes
        let effectiveBreakEnd: Int? = {
            if let breakEnd { return breakEnd }
            if breakStart != nil { return referenceMinutes }
            return nil
        }()

        let breakMinutes: Int = {
            guard let bs = breakStart, let be = effectiveBreakEnd else { return 0 }
            return max(0, be - bs)
        }()

        var workedIntervals: [(Int, Int)] = []
        if let start = clockIn {
            if let bs = breakStart {
                if bs > start {
                    workedIntervals.append((start, bs))
                }
                if let be = breakEnd, let end = liveEnd, end > be {
                    workedIntervals.append((be, end))
                }
            } else if let end = liveEnd, end > start {
                workedIntervals.append((start, end))
            }
        }

        let workedMinutes = workedIntervals.reduce(0) { $0 + max(0, $1.1 - $1.0) }

        // Art. 73 CLT night work (22:00 - 05:00)
        let nightClockMinutes = schedule.trackNightShift ? computeNightMinutes(in: workedIntervals) : 0
        let nightReducedBonusMinutes = Int((Double(nightClockMinutes) * nightHourReductionBonusRatio).rounded())

        let isComplete = (clockIn != nil && clockOut != nil) || entry.status != .normal
        var notices: [CLTNotice] = []

        // Calculate raw delta & tolerance only when the day is complete or compensatory off.
        let rawDelta: Int
        if isComplete {
            rawDelta = workedMinutes - expectedMinutes
        } else {
            rawDelta = 0
        }

        var balanceMinutes = rawDelta
        var toleranceApplied = false

        if isComplete && schedule.useCLTTolerance && !isSundayOrHoliday {
            if let window = scheduleWindow, clockIn != nil, clockOut != nil {
                var deviations: [Int] = []
                if let actualIn = clockIn {
                    deviations.append(abs(actualIn - window.startMinutes))
                }
                if let actualOut = clockOut {
                    deviations.append(abs(actualOut - window.endMinutes))
                }
                if let schedBS = window.breakStartMinutes, let actualBS = breakStart {
                    deviations.append(abs(actualBS - schedBS))
                }
                if let schedBE = window.breakEndMinutes, let actualBE = breakEnd {
                    deviations.append(abs(actualBE - schedBE))
                }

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

        // Art. 71 CLT intrajornada break check
        if workedMinutes > 4 * 60 && (clockOut != nil || (breakStart != nil && breakEnd != nil)) {
            let minBreak = WorkSchedule.minimumRequiredBreakMinutes(forWorkedMinutes: workedMinutes)
            if breakMinutes < minBreak {
                notices.append(
                    CLTNotice(
                        article: "Art. 71 CLT",
                        title: "Insufficient break time",
                        detail: "Worked \(TimeFormatter.duration(workedMinutes)) with \(TimeFormatter.duration(breakMinutes)) break (minimum is \(TimeFormatter.duration(minBreak))).",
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
           let prevOut = prev.punch(of: .clockOut)?.minutesFromMidnight,
           let currIn = clockIn {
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

        // Expected clock-out time for an active workday
        let expectedClockOutMinutes: Int? = {
            guard clockOut == nil, let start = clockIn, expectedMinutes > 0 else { return nil }
            let plannedBreak = scheduleWindow?.breakMinutes ?? 0
            let breakToAccount: Int
            if let bs = breakStart, let be = breakEnd {
                breakToAccount = max(0, be - bs)
            } else if let bs = breakStart, let ref = referenceMinutes {
                breakToAccount = max(plannedBreak, max(0, ref - bs))
            } else {
                breakToAccount = plannedBreak
            }
            return start + expectedMinutes + breakToAccount
        }()

        let overtime50 = (isComplete && !isSundayOrHoliday) ? max(0, balanceMinutes) : 0
        let overtime100 = (isComplete && isSundayOrHoliday) ? max(0, balanceMinutes) : 0
        let deficit = isComplete ? max(0, -balanceMinutes) : 0

        return DailyEvaluation(
            dateKey: entry.dateKey,
            date: date,
            status: entry.status,
            workedMinutes: workedMinutes,
            breakMinutes: breakMinutes,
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
