import Foundation
import Observation
import WidgetKit

enum BalanceRange: String, CaseIterable, Identifiable {
    case week = "Week"
    case month = "Month"
    case all = "All"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        case .all: String(localized: "All")
        }
    }
}

@Observable
@MainActor
final class TimeTrackerStore {
    var schedule: WorkSchedule {
        didSet {
            guard !isReloadingFromDisk else { return }
            save()
            if persistenceURL != nil && schedule != oldValue {
                let updated = schedule
                let today = todayEntry
                let periods = timeOffPeriods
                let allEntries = entries
                Task {
                    await NotificationManager.shared.syncScheduleNotifications(
                        for: updated,
                        timeOffPeriods: periods,
                        entries: allEntries
                    )
                    await NotificationManager.shared.syncProgressNotifications(
                        entry: today,
                        schedule: updated,
                        timeOffPeriods: periods
                    )
                }
                WatchSyncManager.shared.pushSnapshot()
                WidgetCenter.shared.reloadTimelines(ofKind: ChronaWidgetConstants.widgetKind)
            }
        }
    }

    var entries: [WorkEntry] {
        didSet {
            guard !isReloadingFromDisk else { return }
            save()
            if persistenceURL != nil {
                let today = todayEntry
                let currentSchedule = schedule
                let periods = timeOffPeriods
                let allEntries = entries
                Task {
                    await NotificationManager.shared.syncScheduleNotifications(
                        for: currentSchedule,
                        timeOffPeriods: periods,
                        entries: allEntries
                    )
                    await NotificationManager.shared.syncProgressNotifications(
                        entry: today,
                        schedule: currentSchedule,
                        timeOffPeriods: periods
                    )
                }
                WatchSyncManager.shared.pushSnapshot()
                WidgetCenter.shared.reloadTimelines(ofKind: ChronaWidgetConstants.widgetKind)
            }
        }
    }

    var timeOffPeriods: [TimeOffPeriod] {
        didSet {
            guard !isReloadingFromDisk else { return }
            save()
            if persistenceURL != nil && timeOffPeriods != oldValue {
                let today = todayEntry
                let currentSchedule = schedule
                let periods = timeOffPeriods
                let allEntries = entries
                Task {
                    await NotificationManager.shared.syncScheduleNotifications(
                        for: currentSchedule,
                        timeOffPeriods: periods,
                        entries: allEntries
                    )
                    await NotificationManager.shared.syncProgressNotifications(
                        entry: today,
                        schedule: currentSchedule,
                        timeOffPeriods: periods
                    )
                }
                WatchSyncManager.shared.pushSnapshot()
                WidgetCenter.shared.reloadTimelines(ofKind: ChronaWidgetConstants.widgetKind)
            }
        }
    }

    private let persistenceURL: URL?
    private let calendar: Calendar
    private var isReloadingFromDisk = false
    private let hasDarwinObserver: Bool

    init(usePersistence: Bool = true, calendar: Calendar = .current) {
        self.calendar = calendar

        if usePersistence {
            SharedPersistence.migrateLegacyIfNeeded()
            self.persistenceURL = SharedPersistence.persistenceURL()
        } else {
            self.persistenceURL = nil
        }
        self.hasDarwinObserver = (self.persistenceURL != nil)

        if let payload = SharedPersistence.load(from: self.persistenceURL) {
            self.schedule = payload.schedule
            self.entries = payload.entries.sorted { $0.dateKey > $1.dateKey }
            self.timeOffPeriods = payload.timeOffPeriods.sorted { $0.startDateKey > $1.startDateKey }
        } else {
            self.schedule = .defaultCLT8x40
            self.entries = Self.makeSampleEntries(schedule: .defaultCLT8x40, calendar: calendar)
            self.timeOffPeriods = []
            save()
        }

        if self.hasDarwinObserver {
            let observer = Unmanaged.passUnretained(self).toOpaque()
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                observer,
                { _, observer, _, _, _ in
                    guard let observer else { return }
                    let store = Unmanaged<TimeTrackerStore>.fromOpaque(observer).takeUnretainedValue()
                    Task { @MainActor in
                        store.reloadFromPersistence()
                    }
                },
                ChronaWidgetConstants.dataDidChangeNotification as CFString,
                nil,
                .deliverImmediately
            )
        }
    }

    deinit {
        if hasDarwinObserver {
            CFNotificationCenterRemoveObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                Unmanaged.passUnretained(self).toOpaque(),
                CFNotificationName(ChronaWidgetConstants.dataDidChangeNotification as CFString),
                nil
            )
        }
    }

    static func preview() -> TimeTrackerStore {
        TimeTrackerStore(usePersistence: false)
    }

    var todayKey: String {
        DateKey.string(from: Date(), calendar: calendar)
    }

    var todayEntry: WorkEntry {
        if let existing = entry(for: todayKey) {
            if existing.punches.isEmpty && existing.status == .normal,
               let period = timeOffPeriod(on: todayKey) {
                var copy = existing
                copy.status = period.kind.dayStatus
                return copy
            }
            return existing
        }
        if let period = timeOffPeriod(on: todayKey) {
            return WorkEntry(dateKey: todayKey, status: period.kind.dayStatus)
        }
        return WorkEntry(dateKey: todayKey)
    }

    var isTodaySilenced: Bool {
        isDateSilenced(Date())
    }

    func timeOffPeriod(on dateKey: String) -> TimeOffPeriod? {
        timeOffPeriods.first { $0.contains(dateKey: dateKey) }
    }

    func timeOffPeriod(on date: Date) -> TimeOffPeriod? {
        timeOffPeriod(on: DateKey.string(from: date, calendar: calendar))
    }

    func isDateSilenced(_ date: Date) -> Bool {
        NotificationManager.isDateSilenced(
            date,
            timeOffPeriods: timeOffPeriods,
            entries: entries,
            calendar: calendar
        )
    }

    func upsertTimeOffPeriod(_ period: TimeOffPeriod) {
        let normalized = TimeOffPeriod(
            id: period.id,
            kind: period.kind,
            startDateKey: period.startDateKey,
            endDateKey: period.endDateKey,
            notes: period.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if let index = timeOffPeriods.firstIndex(where: { $0.id == normalized.id }) {
            timeOffPeriods[index] = normalized
        } else {
            timeOffPeriods.append(normalized)
        }
        timeOffPeriods.sort { $0.startDateKey > $1.startDateKey }
    }

    func deleteTimeOffPeriod(id: UUID) {
        timeOffPeriods.removeAll { $0.id == id }
    }

    func entry(for dateKey: String) -> WorkEntry? {
        entries.first { $0.dateKey == dateKey }
    }

    func upsert(_ entry: WorkEntry) {
        var normalized = entry
        normalized.punches = normalized.sortedPunches
        if let index = entries.firstIndex(where: { $0.dateKey == normalized.dateKey }) {
            entries[index] = normalized
        } else {
            entries.append(normalized)
        }
        entries.sort { $0.dateKey > $1.dateKey }
    }

    func deleteEntry(dateKey: String) {
        entries.removeAll { $0.dateKey == dateKey }
    }

    /// Appends a new time mark at the current time. Supports any number of marks per day (2, 4, 6, 8+).
    @discardableResult
    func addTimeMarkNow() -> PunchRecord {
        let nowMinutes = TimeFormatter.minutes(from: Date(), calendar: calendar)
        return addTimeMark(dateKey: todayKey, minutes: nowMinutes)
    }

    /// Appends a new time mark at an explicit dateKey and minute (used by Watch sync & background actions).
    @discardableResult
    func addTimeMark(dateKey: String, minutes: Int) -> PunchRecord {
        var entry = entry(for: dateKey) ?? WorkEntry(dateKey: dateKey)
        entry.status = .normal

        // Avoid duplicate mark if an offline queue retries the exact same minute.
        if let existing = entry.sortedPunches.first(where: { $0.minutesFromMidnight == minutes }) {
            return existing
        }

        // Handle overnight punch slightly past midnight when the previous mark is late evening.
        let adjustedMinutes: Int
        if let last = entry.sortedPunches.last, minutes < last.minutesFromMidnight && (last.minutesFromMidnight - minutes) > 360 {
            adjustedMinutes = minutes + 1440
        } else {
            adjustedMinutes = minutes
        }

        entry.addPunch(minutes: adjustedMinutes)
        let added = entry.sortedPunches.last ?? PunchRecord(minutesFromMidnight: adjustedMinutes)
        upsert(entry)
        return added
    }

    func undoLastTodayPunch() {
        var entry = todayEntry
        guard !entry.punches.isEmpty else { return }
        entry.removeLastPunch()
        upsert(entry)
    }

    /// Removes a specific minute (when provided) or the latest punch for `dateKey` idempotently.
    func undoTimeMark(dateKey: String, minutes: Int? = nil) {
        guard var entry = entry(for: dateKey), !entry.punches.isEmpty else { return }
        if let minutes {
            guard let idx = entry.punches.lastIndex(where: { $0.minutesFromMidnight == minutes }) else {
                return
            }
            entry.punches.remove(at: idx)
        } else {
            entry.removeLastPunch()
        }
        upsert(entry)
    }

    func previousEntry(before dateKey: String) -> WorkEntry? {
        entries
            .filter { $0.dateKey < dateKey && $0.lastClockOutMinutes != nil }
            .max { $0.dateKey < $1.dateKey }
    }

    func evaluation(for entry: WorkEntry, referenceDate: Date? = nil) -> DailyEvaluation {
        let refMinutes: Int?
        if entry.dateKey == todayKey, let referenceDate {
            refMinutes = TimeFormatter.minutes(from: referenceDate, calendar: calendar)
        } else {
            refMinutes = nil
        }

        return CLTRulesEngine.evaluate(
            entry: entry,
            schedule: schedule,
            previousEntry: previousEntry(before: entry.dateKey),
            referenceMinutes: refMinutes,
            calendar: calendar
        )
    }

    func allEvaluations() -> [DailyEvaluation] {
        entries
            .sorted { $0.dateKey > $1.dateKey }
            .map { evaluation(for: $0) }
    }

    func evaluations(in range: BalanceRange) -> [DailyEvaluation] {
        let now = Date()
        let filtered: [WorkEntry]
        switch range {
        case .week:
            guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: now) else {
                filtered = entries
                break
            }
            filtered = entries.filter { entry in
                let d = entry.date
                return d >= weekInterval.start && d < weekInterval.end
            }
        case .month:
            guard let monthInterval = calendar.dateInterval(of: .month, for: now) else {
                filtered = entries
                break
            }
            filtered = entries.filter { entry in
                let d = entry.date
                return d >= monthInterval.start && d < monthInterval.end
            }
        case .all:
            filtered = entries
        }

        return filtered
            .sorted { $0.dateKey > $1.dateKey }
            .map { evaluation(for: $0) }
    }

    func overallBalanceSummary() -> BalanceSummary {
        CLTRulesEngine.summarize(evaluations: allEvaluations())
    }

    func summary(for range: BalanceRange) -> BalanceSummary {
        CLTRulesEngine.summarize(evaluations: evaluations(in: range))
    }

    func exportCSV() -> String {
        var lines: [String] = [
            String(localized: "Date,Status,Mark Count,Time Marks,Worked,Break Total,Suppressed Break (Art. 71 §4),Expected,Balance,Tolerance Applied,Interjornada Deficit (Art. 66),Night Minutes,Notes")
        ]

        let yesLabel = String(localized: "Yes")
        let noLabel = String(localized: "No")
        let ordered = entries.sorted { $0.dateKey < $1.dateKey }
        for entry in ordered {
            let eval = evaluation(for: entry)
            let marks = entry.sortedPunches.map { TimeFormatter.clock($0.minutesFromMidnight) }.joined(separator: " | ")
            let safeNotes = entry.notes.replacingOccurrences(of: "\"", with: "\"\"")
            lines.append(
                "\(entry.dateKey),\(entry.status.title),\(entry.punches.count),\"\(marks)\",\(TimeFormatter.compactClockDuration(eval.workedMinutes)),\(TimeFormatter.compactClockDuration(eval.breakMinutes)),\(TimeFormatter.compactClockDuration(eval.suppressedBreakMinutes)),\(TimeFormatter.compactClockDuration(eval.expectedMinutes)),\(TimeFormatter.signedDuration(eval.balanceMinutes)),\(eval.toleranceApplied ? yesLabel : noLabel),\(TimeFormatter.compactClockDuration(eval.interjornadaDeficitMinutes)),\(eval.nightClockMinutes),\"\(safeNotes)\""
            )
        }
        return lines.joined(separator: "\n")
    }

    func loadSampleData() {
        entries = Self.makeSampleEntries(schedule: schedule, calendar: calendar)
    }

    func clearAllEntries() {
        entries = []
    }

    func reloadFromPersistence(pushToWatch: Bool = true) {
        guard let persistenceURL,
              let payload = SharedPersistence.load(from: persistenceURL) else {
            return
        }
        let sortedEntries = payload.entries.sorted { $0.dateKey > $1.dateKey }
        let sortedPeriods = payload.timeOffPeriods.sorted { $0.startDateKey > $1.startDateKey }
        let scheduleChanged = payload.schedule != self.schedule
        let entriesChanged = sortedEntries != self.entries
        let periodsChanged = sortedPeriods != self.timeOffPeriods
        guard scheduleChanged || entriesChanged || periodsChanged else { return }

        isReloadingFromDisk = true
        defer { isReloadingFromDisk = false }

        if scheduleChanged {
            self.schedule = payload.schedule
        }
        if entriesChanged {
            self.entries = sortedEntries
        }
        if periodsChanged {
            self.timeOffPeriods = sortedPeriods
        }

        let updatedSchedule = self.schedule
        let today = self.todayEntry
        let updatedPeriods = self.timeOffPeriods
        let updatedEntries = self.entries
        Task {
            await NotificationManager.shared.syncScheduleNotifications(
                for: updatedSchedule,
                timeOffPeriods: updatedPeriods,
                entries: updatedEntries
            )
            await NotificationManager.shared.syncProgressNotifications(
                entry: today,
                schedule: updatedSchedule,
                timeOffPeriods: updatedPeriods
            )
        }
        if pushToWatch {
            WatchSyncManager.shared.pushSnapshot()
        }
    }

    private func save() {
        guard let persistenceURL else { return }
        let payload = PersistedPayload(
            schedule: schedule,
            entries: entries,
            timeOffPeriods: timeOffPeriods
        )
        SharedPersistence.save(payload, to: persistenceURL)
    }

    /// Generates realistic past-2-week CLT work history including 4-mark, 6-mark, tolerance, deficit, and warning days.
    private static func makeSampleEntries(schedule: WorkSchedule, calendar: Calendar) -> [WorkEntry] {
        let today = calendar.startOfDay(for: Date())
        var result: [WorkEntry] = []

        // Each template specifies offsets in minutes from standard window start/breakStart/breakEnd/end, or custom punch list.
        let templates: [(punches: [Int], note: String)] = [
            // 4 marks: +28m overtime
            ([9*60, 12*60, 13*60, 18*60 + 28], "Sprint delivery review"),
            // 4 marks: tolerance window!
            ([8*60 + 56, 12*60, 13*60 + 3, 18*60 + 2], ""),
            // 6 marks: morning coffee break + lunch break (8h worked)
            ([8*60 + 45, 10*60, 10*60 + 15, 12*60, 13*60, 18*60], "Split shift with coffee break"),
            // 4 marks: -17m deficit
            ([9*60 + 12, 12*60, 13*60, 17*60 + 55], "Doctor appointment morning"),
            // 4 marks: +58m overtime
            ([8*60 + 54, 12*60 + 5, 13*60, 18*60 + 52], "Client deployment window"),
            // 4 marks: exact 8h
            ([9*60, 12*60, 13*60, 18*60], ""),
            // 8 marks: two short pauses + lunch (8h 15m worked)
            ([8*60 + 30, 10*60, 10*60 + 15, 12*60, 13*60, 15*60 + 30, 15*60 + 45, 18*60 + 15], "8-mark day with two pauses"),
            // 4 marks: Art. 71 break warning (only 45m lunch)
            ([8*60 + 55, 12*60, 12*60 + 45, 18*60 + 35], "Short lunch during incident"),
            // 4 marks: -18m deficit
            ([9*60 + 8, 12*60, 13*60, 17*60 + 50], "Traffic delay"),
            // 4 marks: +44m overtime
            ([8*60 + 58, 12*60, 13*60, 18*60 + 42], "Quarterly planning")
        ]

        var templateIndex = 0
        var dayOffset = 1

        while templateIndex < templates.count && dayOffset < 35 {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: today) else {
                dayOffset += 1
                continue
            }
            let weekday = calendar.component(.weekday, from: date)
            if schedule.workingWeekdays.contains(weekday) {
                let t = templates[templateIndex]
                let key = DateKey.string(from: date, calendar: calendar)
                let punches = t.punches.enumerated().map { idx, mins in
                    PunchRecord(
                        minutesFromMidnight: mins,
                        type: t.punches.count == 4 ? PunchType.allCases[safe: idx] : nil
                    )
                }
                result.append(WorkEntry(dateKey: key, status: .normal, punches: punches, notes: t.note))
                templateIndex += 1
            }
            dayOffset += 1
        }

        return result.sorted { $0.dateKey > $1.dateKey }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
