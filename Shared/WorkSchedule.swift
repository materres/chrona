import Foundation

/// Configurable work schedule modeled after Brazilian CLT (Consolidação das Leis do Trabalho).
/// Times are stored as minutes from midnight (0...1439) for timezone-safe calculations.
nonisolated struct WorkSchedule: Codable, Equatable, Sendable {
    var startMinutes: Int
    var breakStartMinutes: Int
    var breakEndMinutes: Int
    var endMinutes: Int

    /// Calendar weekdays (1 = Sunday, 2 = Monday, ..., 7 = Saturday).
    var workingWeekdays: Set<Int>

    /// Optional shorter/custom end time for Friday (common for 44h Mon–Fri CLT schedules: 9h Mon–Thu, 8h Fri).
    var hasCustomFridayEnd: Bool
    var fridayEndMinutes: Int

    /// Optional shorter/custom end time for Saturday (common for 44h Mon–Sat CLT schedules: 8h Mon–Fri, 4h Sat).
    var hasCustomSaturday: Bool
    var saturdayStartMinutes: Int
    var saturdayEndMinutes: Int

    /// Art. 58 § 1º CLT: Variations up to 5 min per punch / 10 min total daily are disregarded.
    var useCLTTolerance: Bool

    /// Art. 73 CLT: Urban night shift reduced hour (22:00 to 05:00, 52m30s = 1h).
    var trackNightShift: Bool

    /// Art. 611-A, III CLT: Allows reducing the >6h intrajornada break minimum to 30m via ACT/CCT.
    var allowCollectiveReducedBreak: Bool = false

    /// STF Tema 1046 / TST: Allows splitting the intrajornada break across multiple pauses via ACT/CCT.
    var allowSplitBreak: Bool = false

    /// Art. 71 caput CLT: Written or collective agreement permitting intrajornada breaks over 2 hours.
    var allowExtendedBreakOver2h: Bool = false

    /// Art. 74 § 2º CLT: Pre-assigned break (pré-assinalação) automatically deducted on 2-mark days spanning the scheduled break.
    var usePreAssignedBreak: Bool = false

    /// Local notification settings for scheduled work reminders.
    var notificationsEnabled: Bool = false
    var notifyOnStart: Bool = true
    var notifyOnBreakStart: Bool = true
    var notifyOnBreakEnd: Bool = true
    var notifyOnEnd: Bool = true
    var notifyOnBreakTimeReached: Bool = true
    var notifyOnWorkedTimeReached: Bool = true

    init(
        startMinutes: Int,
        breakStartMinutes: Int,
        breakEndMinutes: Int,
        endMinutes: Int,
        workingWeekdays: Set<Int>,
        hasCustomFridayEnd: Bool,
        fridayEndMinutes: Int,
        hasCustomSaturday: Bool,
        saturdayStartMinutes: Int,
        saturdayEndMinutes: Int,
        useCLTTolerance: Bool,
        trackNightShift: Bool,
        allowCollectiveReducedBreak: Bool = false,
        allowSplitBreak: Bool = false,
        allowExtendedBreakOver2h: Bool = false,
        usePreAssignedBreak: Bool = false,
        notificationsEnabled: Bool = false,
        notifyOnStart: Bool = true,
        notifyOnBreakStart: Bool = true,
        notifyOnBreakEnd: Bool = true,
        notifyOnEnd: Bool = true,
        notifyOnBreakTimeReached: Bool = true,
        notifyOnWorkedTimeReached: Bool = true
    ) {
        self.startMinutes = startMinutes
        self.breakStartMinutes = breakStartMinutes
        self.breakEndMinutes = breakEndMinutes
        self.endMinutes = endMinutes
        self.workingWeekdays = workingWeekdays
        self.hasCustomFridayEnd = hasCustomFridayEnd
        self.fridayEndMinutes = fridayEndMinutes
        self.hasCustomSaturday = hasCustomSaturday
        self.saturdayStartMinutes = saturdayStartMinutes
        self.saturdayEndMinutes = saturdayEndMinutes
        self.useCLTTolerance = useCLTTolerance
        self.trackNightShift = trackNightShift
        self.allowCollectiveReducedBreak = allowCollectiveReducedBreak
        self.allowSplitBreak = allowSplitBreak
        self.allowExtendedBreakOver2h = allowExtendedBreakOver2h
        self.usePreAssignedBreak = usePreAssignedBreak
        self.notificationsEnabled = notificationsEnabled
        self.notifyOnStart = notifyOnStart
        self.notifyOnBreakStart = notifyOnBreakStart
        self.notifyOnBreakEnd = notifyOnBreakEnd
        self.notifyOnEnd = notifyOnEnd
        self.notifyOnBreakTimeReached = notifyOnBreakTimeReached
        self.notifyOnWorkedTimeReached = notifyOnWorkedTimeReached
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startMinutes = try c.decode(Int.self, forKey: .startMinutes)
        breakStartMinutes = try c.decode(Int.self, forKey: .breakStartMinutes)
        breakEndMinutes = try c.decode(Int.self, forKey: .breakEndMinutes)
        endMinutes = try c.decode(Int.self, forKey: .endMinutes)
        workingWeekdays = try c.decode(Set<Int>.self, forKey: .workingWeekdays)
        hasCustomFridayEnd = try c.decode(Bool.self, forKey: .hasCustomFridayEnd)
        fridayEndMinutes = try c.decode(Int.self, forKey: .fridayEndMinutes)
        hasCustomSaturday = try c.decode(Bool.self, forKey: .hasCustomSaturday)
        saturdayStartMinutes = try c.decode(Int.self, forKey: .saturdayStartMinutes)
        saturdayEndMinutes = try c.decode(Int.self, forKey: .saturdayEndMinutes)
        useCLTTolerance = try c.decode(Bool.self, forKey: .useCLTTolerance)
        trackNightShift = try c.decode(Bool.self, forKey: .trackNightShift)
        allowCollectiveReducedBreak = try c.decodeIfPresent(Bool.self, forKey: .allowCollectiveReducedBreak) ?? false
        allowSplitBreak = try c.decodeIfPresent(Bool.self, forKey: .allowSplitBreak) ?? false
        allowExtendedBreakOver2h = try c.decodeIfPresent(Bool.self, forKey: .allowExtendedBreakOver2h) ?? false
        usePreAssignedBreak = try c.decodeIfPresent(Bool.self, forKey: .usePreAssignedBreak) ?? false
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? false
        notifyOnStart = try c.decodeIfPresent(Bool.self, forKey: .notifyOnStart) ?? true
        notifyOnBreakStart = try c.decodeIfPresent(Bool.self, forKey: .notifyOnBreakStart) ?? true
        notifyOnBreakEnd = try c.decodeIfPresent(Bool.self, forKey: .notifyOnBreakEnd) ?? true
        notifyOnEnd = try c.decodeIfPresent(Bool.self, forKey: .notifyOnEnd) ?? true
        notifyOnBreakTimeReached = try c.decodeIfPresent(Bool.self, forKey: .notifyOnBreakTimeReached) ?? true
        notifyOnWorkedTimeReached = try c.decodeIfPresent(Bool.self, forKey: .notifyOnWorkedTimeReached) ?? true
    }

    static let defaultCLT8x40 = WorkSchedule(
        startMinutes: 9 * 60,        // 09:00
        breakStartMinutes: 12 * 60,  // 12:00
        breakEndMinutes: 13 * 60,    // 13:00
        endMinutes: 18 * 60,         // 18:00
        workingWeekdays: [2, 3, 4, 5, 6],
        hasCustomFridayEnd: false,
        fridayEndMinutes: 18 * 60,
        hasCustomSaturday: false,
        saturdayStartMinutes: 8 * 60,
        saturdayEndMinutes: 12 * 60,
        useCLTTolerance: true,
        trackNightShift: true
    )

    static let clt44MonFri = WorkSchedule(
        startMinutes: 8 * 60,        // 08:00
        breakStartMinutes: 12 * 60,  // 12:00
        breakEndMinutes: 13 * 60,    // 13:00
        endMinutes: 18 * 60,         // 18:00 (9h Mon–Thu)
        workingWeekdays: [2, 3, 4, 5, 6],
        hasCustomFridayEnd: true,
        fridayEndMinutes: 17 * 60,   // 17:00 (8h Fri => 44h total)
        hasCustomSaturday: false,
        saturdayStartMinutes: 8 * 60,
        saturdayEndMinutes: 12 * 60,
        useCLTTolerance: true,
        trackNightShift: true
    )

    static let clt44MonSat = WorkSchedule(
        startMinutes: 8 * 60,        // 08:00
        breakStartMinutes: 12 * 60,  // 12:00
        breakEndMinutes: 13 * 60,    // 13:00
        endMinutes: 17 * 60,         // 17:00 (8h Mon–Fri)
        workingWeekdays: [2, 3, 4, 5, 6, 7],
        hasCustomFridayEnd: false,
        fridayEndMinutes: 17 * 60,
        hasCustomSaturday: true,
        saturdayStartMinutes: 8 * 60,
        saturdayEndMinutes: 12 * 60, // 4h Sat => 44h total
        useCLTTolerance: true,
        trackNightShift: true
    )

    static let clt6x36 = WorkSchedule(
        startMinutes: 8 * 60,        // 08:00
        breakStartMinutes: 11 * 60,  // 11:00
        breakEndMinutes: 11 * 60 + 15, // 11:15 (15m break per Art. 71 § 1º)
        endMinutes: 14 * 60 + 15,    // 14:15 (6h net)
        workingWeekdays: [2, 3, 4, 5, 6, 7],
        hasCustomFridayEnd: false,
        fridayEndMinutes: 14 * 60 + 15,
        hasCustomSaturday: false,
        saturdayStartMinutes: 8 * 60,
        saturdayEndMinutes: 14 * 60 + 15,
        useCLTTolerance: true,
        trackNightShift: true
    )

    /// Standard configured break duration in minutes.
    var breakDurationMinutes: Int {
        max(0, breakEndMinutes - breakStartMinutes)
    }

    /// Standard net daily working minutes (Mon–Thu, or all non-overridden working days).
    var standardDailyMinutes: Int {
        max(0, endMinutes - startMinutes - breakDurationMinutes)
    }

    /// Expected schedule window for a given calendar weekday (1 = Sun ... 7 = Sat).
    func window(forWeekday weekday: Int) -> DayScheduleWindow? {
        guard workingWeekdays.contains(weekday) else { return nil }

        if weekday == 7 && hasCustomSaturday {
            return DayScheduleWindow(
                startMinutes: saturdayStartMinutes,
                breakStartMinutes: nil,
                breakEndMinutes: nil,
                endMinutes: saturdayEndMinutes
            )
        }

        let effectiveEnd = (weekday == 6 && hasCustomFridayEnd) ? fridayEndMinutes : endMinutes
        let hasBreak = breakEndMinutes > breakStartMinutes
            && breakStartMinutes >= startMinutes
            && breakEndMinutes <= effectiveEnd

        return DayScheduleWindow(
            startMinutes: startMinutes,
            breakStartMinutes: hasBreak ? breakStartMinutes : nil,
            breakEndMinutes: hasBreak ? breakEndMinutes : nil,
            endMinutes: effectiveEnd
        )
    }

    func window(for date: Date, calendar: Calendar = .current) -> DayScheduleWindow? {
        window(forWeekday: calendar.component(.weekday, from: date))
    }

    func expectedMinutes(forWeekday weekday: Int) -> Int {
        window(forWeekday: weekday)?.netMinutes ?? 0
    }

    func expectedMinutes(for date: Date, calendar: Calendar = .current) -> Int {
        expectedMinutes(forWeekday: calendar.component(.weekday, from: date))
    }

    /// Total expected weekly minutes based on active working weekdays.
    var weeklyMinutes: Int {
        (1...7).reduce(0) { $0 + expectedMinutes(forWeekday: $1) }
    }

    /// Art. 71 CLT (and Art. 611-A, III when collective reduction is enabled) minimum required break.
    static func minimumRequiredBreakMinutes(
        forWorkedMinutes workedMinutes: Int,
        allowCollectiveReduction: Bool
    ) -> Int {
        if workedMinutes > CLTRuleConstants.standardShiftBreakThresholdMinutes {
            return allowCollectiveReduction
                ? CLTRuleConstants.collectiveReducedMinBreakMinutes
                : CLTRuleConstants.standardShiftMinBreakMinutes
        } else if workedMinutes > CLTRuleConstants.shortShiftBreakThresholdMinutes {
            return CLTRuleConstants.shortShiftMinBreakMinutes
        } else {
            return 0
        }
    }

    static func minimumRequiredBreakMinutes(forWorkedMinutes workedMinutes: Int) -> Int {
        minimumRequiredBreakMinutes(forWorkedMinutes: workedMinutes, allowCollectiveReduction: false)
    }

    func minimumRequiredBreakMinutes(forWorkedMinutes workedMinutes: Int) -> Int {
        Self.minimumRequiredBreakMinutes(
            forWorkedMinutes: workedMinutes,
            allowCollectiveReduction: allowCollectiveReducedBreak
        )
    }

    /// Checks whether the configured standard schedule satisfies CLT rules.
    var scheduleWarnings: [CLTNotice] {
        var notices: [CLTNotice] = []
        let minBreak = minimumRequiredBreakMinutes(forWorkedMinutes: standardDailyMinutes)

        if breakDurationMinutes < minBreak {
            let article = allowCollectiveReducedBreak && standardDailyMinutes > CLTRuleConstants.standardShiftBreakThresholdMinutes
                ? "Art. 71 / 611-A, III CLT"
                : "Art. 71 CLT"
            let floorDetail = allowCollectiveReducedBreak && standardDailyMinutes > CLTRuleConstants.standardShiftBreakThresholdMinutes
                ? String(localized: "Shifts over 6h require at least 30m even with ACT/CCT reduction.")
                : (standardDailyMinutes > CLTRuleConstants.standardShiftBreakThresholdMinutes
                    ? String(localized: "Shifts over 6h require at least \(TimeFormatter.duration(minBreak)) of break.")
                    : String(localized: "Shifts over 4h require at least \(TimeFormatter.duration(minBreak)) of break."))
            notices.append(
                CLTNotice(
                    article: article,
                    title: String(localized: "Break shorter than legal minimum"),
                    detail: floorDetail,
                    severity: .warning
                )
            )
        }

        if breakDurationMinutes > CLTRuleConstants.maxDailyBreakMinutes && !allowExtendedBreakOver2h {
            notices.append(
                CLTNotice(
                    article: "Art. 71 CLT",
                    title: String(localized: "Break exceeds 2 hours"),
                    detail: String(localized: "Intrajornada breaks above 2h require a written or collective bargaining agreement."),
                    severity: .info
                )
            )
        }

        if workingWeekdays.count >= 7 {
            notices.append(
                CLTNotice(
                    article: "Art. 67 CLT / CF Art. 7º XV",
                    title: String(localized: "No weekly rest day (DSR)"),
                    detail: String(localized: "Brazilian CLT mandates at least 24 consecutive hours of weekly paid rest (preferentially on Sundays)."),
                    severity: .warning
                )
            )
        }

        if standardDailyMinutes > CLTRuleConstants.maxDailyWorkedMinutes {
            notices.append(
                CLTNotice(
                    article: "Art. 59 CLT",
                    title: String(localized: "Daily shift exceeds 10h ceiling"),
                    detail: String(localized: "Regular journey (8h) plus overtime (max 2h) cannot exceed 10h per day."),
                    severity: .warning
                )
            )
        }

        if weeklyMinutes > CLTRuleConstants.maxWeeklyWorkedMinutes {
            notices.append(
                CLTNotice(
                    article: "Art. 58 CLT / CF Art. 7º XIII",
                    title: String(localized: "Weekly schedule above 44 hours"),
                    detail: String(localized: "Standard CLT maximum is 44h per week (\(TimeFormatter.duration(weeklyMinutes)) configured)."),
                    severity: .warning
                )
            )
        }

        return notices
    }
}

nonisolated struct DayScheduleWindow: Equatable, Sendable {
    let startMinutes: Int
    let breakStartMinutes: Int?
    let breakEndMinutes: Int?
    let endMinutes: Int

    var breakMinutes: Int {
        guard let breakStartMinutes, let breakEndMinutes else { return 0 }
        return max(0, breakEndMinutes - breakStartMinutes)
    }

    var netMinutes: Int {
        max(0, endMinutes - startMinutes - breakMinutes)
    }
}

nonisolated struct WorkSchedulePreset: Identifiable, Sendable {
    let id: String
    let schedule: WorkSchedule

    var title: String {
        switch id {
        case "clt-8x40": String(localized: "8h • 40h/wk")
        case "clt-44-monfri": String(localized: "44h Mon–Fri")
        case "clt-44-monsat": String(localized: "44h Mon–Sat")
        case "clt-6x36": String(localized: "6h • 36h/wk")
        default: id
        }
    }

    var subtitle: String {
        switch id {
        case "clt-8x40": String(localized: "Mon–Fri • 09:00–18:00")
        case "clt-44-monfri": String(localized: "9h Mon–Thu • 8h Fri")
        case "clt-44-monsat": String(localized: "8h Mon–Fri • 4h Sat")
        case "clt-6x36": String(localized: "Mon–Sat • 15m break")
        default: ""
        }
    }

    static let all: [WorkSchedulePreset] = [
        WorkSchedulePreset(id: "clt-8x40", schedule: .defaultCLT8x40),
        WorkSchedulePreset(id: "clt-44-monfri", schedule: .clt44MonFri),
        WorkSchedulePreset(id: "clt-44-monsat", schedule: .clt44MonSat),
        WorkSchedulePreset(id: "clt-6x36", schedule: .clt6x36)
    ]
}
