import Foundation

nonisolated enum CLTRuleConstants {
    /// Art. 58 § 1º CLT & Súmula 366 TST: max variation per punch and daily total.
    static let maxPunchToleranceMinutes = 5
    static let maxDailyToleranceMinutes = 10

    /// Art. 59 CLT: max 2h daily overtime, max 10h total daily worked time.
    static let maxDailyOvertimeMinutes = 120
    static let maxDailyWorkedMinutes = 10 * 60

    /// Art. 58 CLT / CF Art. 7º XIII: standard 44h weekly ceiling.
    static let maxWeeklyWorkedMinutes = 44 * 60

    /// Art. 66 CLT & OJ 355 SDI-1 TST: minimum 11 consecutive hours between shifts.
    static let minInterjornadaMinutes = 11 * 60

    /// Art. 71 CLT intrajornada break thresholds and statutory minimums.
    static let shortShiftBreakThresholdMinutes = 4 * 60
    static let standardShiftBreakThresholdMinutes = 6 * 60
    static let shortShiftMinBreakMinutes = 15
    static let standardShiftMinBreakMinutes = 60
    /// Art. 611-A, III CLT: minimum floor when reduced via ACT/CCT.
    static let collectiveReducedMinBreakMinutes = 30
    /// Art. 71 caput CLT: maximum standard break without written/collective agreement.
    static let maxDailyBreakMinutes = 120

    /// Art. 73 CLT: urban night shift window (22:00 to 05:00) and reduced-hour credit.
    static let nightStartMinutes = 22 * 60
    static let nightEndNextDayMinutes = 29 * 60
    static let morningNightEndMinutes = 5 * 60
    /// Súmula 60, II TST: minimum night hours in 22:00–05:00 to qualify for post-05:00 extension.
    static let nightExtensionQualificationMinutes = 4 * 60
    /// Night hour is 52m30s (3150s) instead of 60m (3600s) -> factor = 8/7 (~1.142857)
    static let nightHourReductionBonusRatio = (60.0 / 52.5) - 1.0
}

nonisolated enum CLTNoticeSeverity: String, Sendable {
    case info
    case warning
    case critical
}

nonisolated struct CLTNotice: Identifiable, Equatable, Sendable {
    var id: String { "\(article)-\(title)" }
    let article: String
    let title: String
    let detail: String
    let severity: CLTNoticeSeverity
}

nonisolated enum TimeFormatter {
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

nonisolated struct BreakEvaluation: Equatable, Sendable {
    let totalMinutes: Int
    let longestContinuousMinutes: Int
    let effectiveMinutes: Int
    let requiredMinimumMinutes: Int
    let suppressedMinutes: Int
    let exceededMaximumMinutes: Int
    let breakCount: Int
    let wasPreAssigned: Bool
}

nonisolated struct DailyEvaluation: Equatable, Sendable {
    let dateKey: String
    let date: Date
    let status: DayStatus
    let workedMinutes: Int
    let breakMinutes: Int
    let longestBreakMinutes: Int
    let requiredBreakMinutes: Int
    let suppressedBreakMinutes: Int
    let usedPreAssignedBreak: Bool
    let breakCount: Int
    let expectedMinutes: Int
    let rawDeltaMinutes: Int
    let balanceMinutes: Int
    let toleranceApplied: Bool
    let overtime50Minutes: Int
    let overtime100Minutes: Int
    let deficitMinutes: Int
    let interjornadaDeficitMinutes: Int
    let nightClockMinutes: Int
    let nightExtendedMinutes: Int
    let nightReducedBonusMinutes: Int
    let isSundayOrHoliday: Bool
    let isComplete: Bool
    let expectedClockOutMinutes: Int?
    let notices: [CLTNotice]

    var hasWarnings: Bool {
        notices.contains { $0.severity == .warning || $0.severity == .critical }
    }
}

nonisolated struct BalanceSummary: Equatable, Sendable {
    let totalBalanceMinutes: Int
    let totalWorkedMinutes: Int
    let totalExpectedMinutes: Int
    let overtime50Minutes: Int
    let overtime100Minutes: Int
    let deficitMinutes: Int
    let suppressedBreakMinutes: Int
    let interjornadaDeficitMinutes: Int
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
        suppressedBreakMinutes: 0,
        interjornadaDeficitMinutes: 0,
        toleranceAbsorbedDays: 0,
        nightClockMinutes: 0,
        nightReducedBonusMinutes: 0,
        alertDaysCount: 0,
        daysCount: 0
    )
}

nonisolated enum CLTRulesEngine {
    static let maxPunchTolerance = CLTRuleConstants.maxPunchToleranceMinutes
    static let maxDailyTolerance = CLTRuleConstants.maxDailyToleranceMinutes
    static let maxDailyOvertimeMinutes = CLTRuleConstants.maxDailyOvertimeMinutes
    static let minInterjornadaMinutes = CLTRuleConstants.minInterjornadaMinutes
    static let nightHourReductionBonusRatio = CLTRuleConstants.nightHourReductionBonusRatio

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

        let intervals = extractIntervals(
            sortedPunches: sorted,
            scheduleWindow: scheduleWindow,
            schedule: schedule,
            status: entry.status,
            referenceMinutes: referenceMinutes
        )
        let workedMinutes = intervals.workedIntervals.reduce(0) { $0 + max(0, $1.1 - $1.0) }

        var notices: [CLTNotice] = []

        // Art. 58 § 1º CLT & Súmula 366 TST punch tolerance.
        let rawDelta = isComplete ? (workedMinutes - expectedMinutes) : 0
        let toleranceResult = evaluateTolerance(
            rawDelta: rawDelta,
            sortedPunches: sorted,
            scheduleWindow: scheduleWindow,
            wasPreAssignedBreak: intervals.wasPreAssignedBreak,
            isComplete: isComplete,
            status: entry.status,
            isSundayOrHoliday: isSundayOrHoliday,
            schedule: schedule
        )
        if let notice = toleranceResult.notice {
            notices.append(notice)
        }

        // Art. 71, § 4º, Art. 611-A, III, STF Tema 1046, and Art. 74 § 2º break rules.
        let breakResult = evaluateBreak(
            workedMinutes: workedMinutes,
            breakDurations: intervals.breakDurations,
            wasPreAssigned: intervals.wasPreAssignedBreak,
            isComplete: isComplete,
            status: entry.status,
            schedule: schedule
        )
        notices.append(contentsOf: breakResult.notices)

        // Art. 59 CLT daily overtime (2h) and total shift ceiling (10h).
        let overtimeMinutes = max(0, toleranceResult.balanceMinutes)
        notices.append(
            contentsOf: evaluateOvertimeLimits(
                workedMinutes: workedMinutes,
                overtimeMinutes: overtimeMinutes,
                isComplete: isComplete,
                isSundayOrHoliday: isSundayOrHoliday,
                status: entry.status
            )
        )

        // Art. 66 CLT & OJ 355 SDI-1 TST interjornada (11h consecutive rest).
        let interjornada = evaluateInterjornada(
            entry: entry,
            previousEntry: previousEntry,
            calendar: calendar
        )
        if let notice = interjornada.notice {
            notices.append(notice)
        }

        // Art. 73 CLT & Súmula 60, II TST night shift and post-05:00 extension.
        let night = evaluateNightShift(
            intervals: intervals.workedIntervals,
            trackNightShift: schedule.trackNightShift
        )
        if let notice = night.notice {
            notices.append(notice)
        }

        // Unpaired time mark notice for past incomplete days.
        if !isComplete && referenceMinutes == nil && !sorted.isEmpty {
            notices.append(
                CLTNotice(
                    article: String(localized: "Incomplete Marks"),
                    title: String(localized: "Unpaired time mark"),
                    detail: String(localized: "\(sorted.count) marks recorded. Add a closing mark to calculate the day's balance."),
                    severity: .warning
                )
            )
        }

        let expectedClockOutMinutes = computeExpectedClockOut(
            entry: entry,
            closedWorkedMinutes: intervals.closedWorkedMinutes,
            totalBreakMinutes: breakResult.evaluation.totalMinutes,
            expectedMinutes: expectedMinutes,
            scheduleWindow: scheduleWindow
        )

        let overtime50 = (isComplete && !isSundayOrHoliday) ? max(0, toleranceResult.balanceMinutes) : 0
        let overtime100 = (isComplete && isSundayOrHoliday) ? max(0, toleranceResult.balanceMinutes) : 0
        let deficit = isComplete ? max(0, -toleranceResult.balanceMinutes) : 0

        return DailyEvaluation(
            dateKey: entry.dateKey,
            date: date,
            status: entry.status,
            workedMinutes: workedMinutes,
            breakMinutes: breakResult.evaluation.totalMinutes,
            longestBreakMinutes: breakResult.evaluation.longestContinuousMinutes,
            requiredBreakMinutes: breakResult.evaluation.requiredMinimumMinutes,
            suppressedBreakMinutes: breakResult.evaluation.suppressedMinutes,
            usedPreAssignedBreak: breakResult.evaluation.wasPreAssigned,
            breakCount: breakResult.evaluation.breakCount,
            expectedMinutes: expectedMinutes,
            rawDeltaMinutes: rawDelta,
            balanceMinutes: toleranceResult.balanceMinutes,
            toleranceApplied: toleranceResult.toleranceApplied,
            overtime50Minutes: overtime50,
            overtime100Minutes: overtime100,
            deficitMinutes: deficit,
            interjornadaDeficitMinutes: interjornada.deficitMinutes,
            nightClockMinutes: night.clockMinutes,
            nightExtendedMinutes: night.extendedMinutes,
            nightReducedBonusMinutes: night.reducedBonusMinutes,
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
            suppressedBreakMinutes: completed.reduce(0) { $0 + $1.suppressedBreakMinutes },
            interjornadaDeficitMinutes: completed.reduce(0) { $0 + $1.interjornadaDeficitMinutes },
            toleranceAbsorbedDays: completed.filter(\.toleranceApplied).count,
            nightClockMinutes: completed.reduce(0) { $0 + $1.nightClockMinutes },
            nightReducedBonusMinutes: completed.reduce(0) { $0 + $1.nightReducedBonusMinutes },
            alertDaysCount: completed.filter(\.hasWarnings).count,
            daysCount: completed.count
        )
    }

    // MARK: - Modular Rule Helpers

    static func extractIntervals(
        sortedPunches: [PunchRecord],
        scheduleWindow: DayScheduleWindow?,
        schedule: WorkSchedule,
        status: DayStatus,
        referenceMinutes: Int?
    ) -> (workedIntervals: [(Int, Int)], closedWorkedMinutes: Int, breakDurations: [Int], wasPreAssignedBreak: Bool) {
        // Art. 74 § 2º CLT: Pre-assigned break (pré-assinalação) on 2-mark normal days spanning the scheduled break.
        if schedule.usePreAssignedBreak,
           status == .normal,
           sortedPunches.count == 2,
           let window = scheduleWindow,
           let bs = window.breakStartMinutes,
           let be = window.breakEndMinutes,
           be > bs {
            let start = sortedPunches[0].minutesFromMidnight
            let end = sortedPunches[1].minutesFromMidnight
            if start < bs && end > be {
                let firstSpan = bs - start
                let secondSpan = end - be
                return (
                    workedIntervals: [(start, bs), (be, end)],
                    closedWorkedMinutes: firstSpan + secondSpan,
                    breakDurations: [be - bs],
                    wasPreAssignedBreak: true
                )
            }
        }

        var workedIntervals: [(Int, Int)] = []
        var closedWorkedMinutes = 0

        var idx = 0
        while idx < sortedPunches.count {
            let start = sortedPunches[idx].minutesFromMidnight
            if idx + 1 < sortedPunches.count {
                let end = sortedPunches[idx + 1].minutesFromMidnight
                if end > start {
                    workedIntervals.append((start, end))
                    closedWorkedMinutes += (end - start)
                }
            } else if let ref = referenceMinutes, ref > start {
                workedIntervals.append((start, ref))
            }
            idx += 2
        }

        var breakDurations: [Int] = []
        var gapIdx = 1
        while gapIdx + 1 < sortedPunches.count {
            let breakStart = sortedPunches[gapIdx].minutesFromMidnight
            let breakEnd = sortedPunches[gapIdx + 1].minutesFromMidnight
            if breakEnd > breakStart {
                breakDurations.append(breakEnd - breakStart)
            }
            gapIdx += 2
        }

        return (workedIntervals, closedWorkedMinutes, breakDurations, false)
    }

    static func evaluateBreak(
        workedMinutes: Int,
        breakDurations: [Int],
        wasPreAssigned: Bool,
        isComplete: Bool,
        status: DayStatus,
        schedule: WorkSchedule
    ) -> (evaluation: BreakEvaluation, notices: [CLTNotice]) {
        let totalMinutes = breakDurations.reduce(0, +)
        let longestContinuousMinutes = breakDurations.max() ?? 0
        let effectiveMinutes = schedule.allowSplitBreak ? totalMinutes : longestContinuousMinutes
        let requiredMin = status == .normal
            ? schedule.minimumRequiredBreakMinutes(forWorkedMinutes: workedMinutes)
            : 0

        var suppressedMinutes = 0
        var exceededMaxMinutes = 0
        var notices: [CLTNotice] = []

        if isComplete && status == .normal {
            if requiredMin > 0 && effectiveMinutes < requiredMin {
                suppressedMinutes = requiredMin - effectiveMinutes
                let isCollectiveReduced = schedule.allowCollectiveReducedBreak
                    && workedMinutes > CLTRuleConstants.standardShiftBreakThresholdMinutes
                let article = isCollectiveReduced ? "Art. 71 § 4º / 611-A, III CLT" : "Art. 71 § 4º CLT"
                let detailText: String
                if !schedule.allowSplitBreak && breakDurations.count > 1 {
                    detailText = String(localized: "Worked \(TimeFormatter.duration(workedMinutes)) with \(TimeFormatter.duration(effectiveMinutes)) effective break (longest continuous: \(TimeFormatter.duration(longestContinuousMinutes)), total: \(TimeFormatter.duration(totalMinutes))); minimum is \(TimeFormatter.duration(requiredMin)). \(TimeFormatter.duration(suppressedMinutes)) owed at +50% (indemnity, Reforma Trabalhista).")
                } else if schedule.allowSplitBreak && breakDurations.count > 1 {
                    detailText = String(localized: "Worked \(TimeFormatter.duration(workedMinutes)) with \(TimeFormatter.duration(effectiveMinutes)) effective break (combined across \(breakDurations.count) pauses); minimum is \(TimeFormatter.duration(requiredMin)). \(TimeFormatter.duration(suppressedMinutes)) owed at +50% (indemnity, Reforma Trabalhista).")
                } else {
                    detailText = String(localized: "Worked \(TimeFormatter.duration(workedMinutes)) with \(TimeFormatter.duration(effectiveMinutes)) effective break; minimum is \(TimeFormatter.duration(requiredMin)). \(TimeFormatter.duration(suppressedMinutes)) owed at +50% (indemnity, Reforma Trabalhista).")
                }
                notices.append(
                    CLTNotice(
                        article: article,
                        title: String(localized: "Suppressed break time (\(TimeFormatter.duration(suppressedMinutes)))"),
                        detail: detailText,
                        severity: .warning
                    )
                )
            }

            if totalMinutes > CLTRuleConstants.maxDailyBreakMinutes && !schedule.allowExtendedBreakOver2h {
                exceededMaxMinutes = totalMinutes - CLTRuleConstants.maxDailyBreakMinutes
                notices.append(
                    CLTNotice(
                        article: "Art. 71 CLT",
                        title: String(localized: "Break exceeded 2 hours"),
                        detail: String(localized: "Total break of \(TimeFormatter.duration(totalMinutes)) exceeds the standard 2h ceiling by \(TimeFormatter.duration(exceededMaxMinutes)) without a configured written/collective agreement."),
                        severity: .info
                    )
                )
            }

            if wasPreAssigned {
                notices.append(
                    CLTNotice(
                        article: "Art. 74 § 2º CLT",
                        title: String(localized: "Pre-assigned break applied"),
                        detail: String(localized: "Scheduled \(TimeFormatter.duration(totalMinutes)) break was deducted automatically from the 2-mark shift."),
                        severity: .info
                    )
                )
            }
        }

        let eval = BreakEvaluation(
            totalMinutes: totalMinutes,
            longestContinuousMinutes: longestContinuousMinutes,
            effectiveMinutes: effectiveMinutes,
            requiredMinimumMinutes: requiredMin,
            suppressedMinutes: suppressedMinutes,
            exceededMaximumMinutes: exceededMaxMinutes,
            breakCount: breakDurations.count,
            wasPreAssigned: wasPreAssigned
        )
        return (eval, notices)
    }

    static func evaluateTolerance(
        rawDelta: Int,
        sortedPunches: [PunchRecord],
        scheduleWindow: DayScheduleWindow?,
        wasPreAssignedBreak: Bool,
        isComplete: Bool,
        status: DayStatus,
        isSundayOrHoliday: Bool,
        schedule: WorkSchedule
    ) -> (balanceMinutes: Int, toleranceApplied: Bool, notice: CLTNotice?) {
        guard isComplete,
              schedule.useCLTTolerance,
              !isSundayOrHoliday,
              status == .normal,
              rawDelta != 0 else {
            return (rawDelta, false, nil)
        }

        let maxPunch = CLTRuleConstants.maxPunchToleranceMinutes
        let maxDaily = CLTRuleConstants.maxDailyToleranceMinutes

        if let window = scheduleWindow {
            if sortedPunches.count == 4,
               let schedBS = window.breakStartMinutes,
               let schedBE = window.breakEndMinutes {
                let deviations = [
                    abs(sortedPunches[0].minutesFromMidnight - window.startMinutes),
                    abs(sortedPunches[1].minutesFromMidnight - schedBS),
                    abs(sortedPunches[2].minutesFromMidnight - schedBE),
                    abs(sortedPunches[3].minutesFromMidnight - window.endMinutes)
                ]
                let maxSingle = deviations.max() ?? 0
                let totalDeviation = deviations.reduce(0, +)
                if maxSingle <= maxPunch && totalDeviation <= maxDaily {
                    return (
                        0,
                        true,
                        CLTNotice(
                            article: "Art. 58 § 1º CLT",
                            title: String(localized: "Within tolerance window"),
                            detail: String(localized: "Punch variation (\(TimeFormatter.duration(abs(rawDelta)))) stays within 5 min/punch and 10 min/day (Súmula 366 TST)."),
                            severity: .info
                        )
                    )
                }
                return (rawDelta, false, nil)
            }

            if sortedPunches.count == 2 && (window.breakMinutes == 0 || wasPreAssignedBreak) {
                let startDev = abs(sortedPunches[0].minutesFromMidnight - window.startMinutes)
                let endDev = abs(sortedPunches[1].minutesFromMidnight - window.endMinutes)
                if max(startDev, endDev) <= maxPunch && (startDev + endDev) <= maxDaily {
                    return (
                        0,
                        true,
                        CLTNotice(
                            article: "Art. 58 § 1º CLT",
                            title: String(localized: "Within tolerance window"),
                            detail: String(localized: "Punch variation (\(TimeFormatter.duration(abs(rawDelta)))) stays within 5 min/punch and 10 min/day (Súmula 366 TST)."),
                            severity: .info
                        )
                    )
                }
                return (rawDelta, false, nil)
            }

            if sortedPunches.count >= 6 {
                let startDev = abs(sortedPunches[0].minutesFromMidnight - window.startMinutes)
                let endDev = abs(sortedPunches[sortedPunches.count - 1].minutesFromMidnight - window.endMinutes)
                if max(startDev, endDev) <= maxPunch && abs(rawDelta) <= maxDaily {
                    return (
                        0,
                        true,
                        CLTNotice(
                            article: "Art. 58 § 1º CLT",
                            title: String(localized: "Within tolerance window"),
                            detail: String(localized: "Variation (\(TimeFormatter.duration(abs(rawDelta)))) stays within 5 min on entry/exit and 10 min/day (Súmula 366 TST)."),
                            severity: .info
                        )
                    )
                }
                return (rawDelta, false, nil)
            }

            if sortedPunches.count == 2 {
                let startDev = abs(sortedPunches[0].minutesFromMidnight - window.startMinutes)
                let endDev = abs(sortedPunches[1].minutesFromMidnight - window.endMinutes)
                if max(startDev, endDev) <= maxPunch && (startDev + endDev) <= maxDaily {
                    return (
                        0,
                        true,
                        CLTNotice(
                            article: "Art. 58 § 1º CLT",
                            title: String(localized: "Within tolerance window"),
                            detail: String(localized: "Punch variation (\(TimeFormatter.duration(abs(rawDelta)))) stays within 5 min/punch and 10 min/day (Súmula 366 TST)."),
                            severity: .info
                        )
                    )
                }
                return (rawDelta, false, nil)
            }
        }

        if abs(rawDelta) <= maxDaily {
            return (
                0,
                true,
                CLTNotice(
                    article: "Art. 58 § 1º CLT",
                    title: String(localized: "Within 10 min daily tolerance"),
                    detail: String(localized: "Variation of \(TimeFormatter.duration(abs(rawDelta))) is disregarded by CLT rules."),
                    severity: .info
                )
            )
        }

        return (rawDelta, false, nil)
    }

    static func evaluateOvertimeLimits(
        workedMinutes: Int,
        overtimeMinutes: Int,
        isComplete: Bool,
        isSundayOrHoliday: Bool,
        status: DayStatus
    ) -> [CLTNotice] {
        guard isComplete, status == .normal else { return [] }
        var notices: [CLTNotice] = []

        if !isSundayOrHoliday && overtimeMinutes > CLTRuleConstants.maxDailyOvertimeMinutes {
            notices.append(
                CLTNotice(
                    article: "Art. 59 CLT",
                    title: String(localized: "Overtime exceeded 2h limit"),
                    detail: String(localized: "Daily overtime of \(TimeFormatter.duration(overtimeMinutes)) surpasses the standard 2h CLT cap."),
                    severity: .critical
                )
            )
        }

        if workedMinutes > CLTRuleConstants.maxDailyWorkedMinutes {
            notices.append(
                CLTNotice(
                    article: "Art. 59 § 2º CLT",
                    title: String(localized: "Daily shift exceeded 10h ceiling"),
                    detail: String(localized: "Total worked time of \(TimeFormatter.duration(workedMinutes)) exceeds the maximum 10h daily limit (even under Hours Bank)."),
                    severity: .warning
                )
            )
        }

        return notices
    }

    static func evaluateInterjornada(
        entry: WorkEntry,
        previousEntry: WorkEntry?,
        calendar: Calendar
    ) -> (deficitMinutes: Int, notice: CLTNotice?) {
        guard let prev = previousEntry,
              let prevOut = prev.lastClockOutMinutes,
              let currIn = entry.firstClockInMinutes else {
            return (0, nil)
        }

        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: prev.date),
            to: calendar.startOfDay(for: entry.date)
        ).day ?? 1

        guard dayDiff >= 1 else { return (0, nil) }

        let restMinutes = (dayDiff * 1440 - prevOut) + currIn
        guard restMinutes < CLTRuleConstants.minInterjornadaMinutes else {
            return (0, nil)
        }

        let deficit = CLTRuleConstants.minInterjornadaMinutes - restMinutes
        let notice = CLTNotice(
            article: "Art. 66 CLT / OJ 355 TST",
            title: String(localized: "Rest below 11 hours"),
            detail: String(localized: "Only \(TimeFormatter.duration(restMinutes)) elapsed between previous clock-out (\(TimeFormatter.clock(prevOut))) and clock-in (\(TimeFormatter.clock(currIn))). \(TimeFormatter.duration(deficit)) suppressed rest owed at +50%."),
            severity: .critical
        )
        return (deficit, notice)
    }

    static func evaluateNightShift(
        intervals: [(Int, Int)],
        trackNightShift: Bool
    ) -> (clockMinutes: Int, extendedMinutes: Int, reducedBonusMinutes: Int, notice: CLTNotice?) {
        guard trackNightShift else { return (0, 0, 0, nil) }

        let morningWindow = (0, CLTRuleConstants.morningNightEndMinutes)
        let overnightWindow = (CLTRuleConstants.nightStartMinutes, CLTRuleConstants.nightEndNextDayMinutes)

        let morningNightMinutes = overlapMinutes(in: intervals, with: [morningWindow])
        let overnightNightMinutes = overlapMinutes(in: intervals, with: [overnightWindow])
        let clockMinutes = morningNightMinutes + overnightNightMinutes

        // Súmula 60, II TST: Post-05:00 extension (prorrogação) qualifies when shift worked the night window (>=4h).
        let extendedMinutes: Int
        if overnightNightMinutes >= CLTRuleConstants.nightExtensionQualificationMinutes {
            extendedMinutes = overlapMinutes(in: intervals, with: [(CLTRuleConstants.nightEndNextDayMinutes, Int.max)])
        } else {
            extendedMinutes = 0
        }

        let totalNightCreditedBase = clockMinutes + extendedMinutes
        let reducedBonusMinutes = Int((Double(totalNightCreditedBase) * CLTRuleConstants.nightHourReductionBonusRatio).rounded())

        guard totalNightCreditedBase > 0 else {
            return (0, 0, 0, nil)
        }

        let article = extendedMinutes > 0 ? "Art. 73 CLT / Súmula 60, II TST" : "Art. 73 CLT"
        let detail: String
        if extendedMinutes > 0 {
            detail = String(localized: "\(TimeFormatter.duration(clockMinutes)) between 22:00–05:00 + \(TimeFormatter.duration(extendedMinutes)) post-05:00 extension (+\(TimeFormatter.duration(reducedBonusMinutes)) reduced-hour credit).")
        } else {
            detail = String(localized: "\(TimeFormatter.duration(clockMinutes)) between 22:00–05:00 (+\(TimeFormatter.duration(reducedBonusMinutes)) reduced-hour credit).")
        }

        return (
            clockMinutes,
            extendedMinutes,
            reducedBonusMinutes,
            CLTNotice(
                article: article,
                title: String(localized: "Night shift hours detected"),
                detail: detail,
                severity: .info
            )
        )
    }

    static func computeExpectedClockOut(
        entry: WorkEntry,
        closedWorkedMinutes: Int,
        totalBreakMinutes: Int,
        expectedMinutes: Int,
        scheduleWindow: DayScheduleWindow?
    ) -> Int? {
        let sorted = entry.sortedPunches
        guard !entry.isComplete,
              sorted.count % 2 == 1,
              let openStart = sorted.last?.minutesFromMidnight,
              expectedMinutes > 0 else {
            return nil
        }
        let remainingWork = max(0, expectedMinutes - closedWorkedMinutes)
        let plannedBreak = scheduleWindow?.breakMinutes ?? 0
        let remainingPlannedBreak = max(0, plannedBreak - totalBreakMinutes)
        return openStart + remainingWork + remainingPlannedBreak
    }

    private static func overlapMinutes(in intervals: [(Int, Int)], with windows: [(Int, Int)]) -> Int {
        var total = 0
        for interval in intervals {
            for window in windows {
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
