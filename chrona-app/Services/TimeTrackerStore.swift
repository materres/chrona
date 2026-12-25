import Foundation
import Observation
import WidgetKit

enum BalanceRange: String, CaseIterable, Identifiable {
    case week = "Week"
    case month = "Month"
    case all = "All"

    var id: String { rawValue }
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
                Task {
                    await NotificationManager.shared.syncScheduleNotifications(for: updated)
                    await NotificationManager.shared.syncProgressNotifications(entry: today, schedule: updated)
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
                Task {
                    await NotificationManager.shared.syncProgressNotifications(entry: today, schedule: currentSchedule)
                }
                WatchSyncManager.shared.pushSnapshot()
                WidgetCenter.shared.reloadTimelines(ofKind: ChronaWidgetConstants.widgetKind)
            }
        }
    }

    private let persistenceURL: URL?
    private let calendar: Calendar
    private var isReloadingFromDisk = false
    nonisolated(unsafe) private var isObservingDarwinNotification = false

    init(usePersistence: Bool = true, calendar: Calendar = .current) {
        self.calendar = calendar

        if usePersistence {
            SharedPersistence.migrateLegacyIfNeeded()
            self.persistenceURL = SharedPersistence.persistenceURL()
        } else {
            self.persistenceURL = nil
        }

        if let payload = SharedPersistence.load(from: self.persistenceURL) {
            self.schedule = payload.schedule
            self.entries = payload.entries.sorted { $0.dateKey > $1.dateKey }
        } else {
            self.schedule = .defaultCLT8x40
            self.entries = Self.makeSampleEntries(schedule: .defaultCLT8x40, calendar: calendar)
            save()
        }

        if self.persistenceURL != nil {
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
            self.isObservingDarwinNotification = true
        }
    }

    deinit {
        if isObservingDarwinNotification {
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
        entry(for: todayKey) ?? WorkEntry(dateKey: todayKey)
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
            "Date,Status,Mark Count,Time Marks,Worked,Break Total,Suppressed Break (Art. 71 §4),Expected,Balance,Tolerance Applied,Interjornada Deficit (Art. 66),Night Minutes,Notes"
        ]

        let ordered = entries.sorted { $0.dateKey < $1.dateKey }
        for entry in ordered {
            let eval = evaluation(for: entry)
            let marks = entry.sortedPunches.map { TimeFormatter.clock($0.minutesFromMidnight) }.joined(separator: " | ")
            let safeNotes = entry.notes.replacingOccurrences(of: "\"", with: "\"\"")
            lines.append(
                "\(entry.dateKey),\(entry.status.title),\(entry.punches.count),\"\(marks)\",\(TimeFormatter.compactClockDuration(eval.workedMinutes)),\(TimeFormatter.compactClockDuration(eval.breakMinutes)),\(TimeFormatter.compactClockDuration(eval.suppressedBreakMinutes)),\(TimeFormatter.compactClockDuration(eval.expectedMinutes)),\(TimeFormatter.signedDuration(eval.balanceMinutes)),\(eval.toleranceApplied ? "Yes" : "No"),\(TimeFormatter.compactClockDuration(eval.interjornadaDeficitMinutes)),\(eval.nightClockMinutes),\"\(safeNotes)\""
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

    func reloadFromPersistence() {
        guard let persistenceURL,
              let payload = SharedPersistence.load(from: persistenceURL) else {
            return
        }
        let sortedEntries = payload.entries.sorted { $0.dateKey > $1.dateKey }
        let scheduleChanged = payload.schedule != self.schedule
        let entriesChanged = sortedEntries != self.entries
        guard scheduleChanged || entriesChanged else { return }

        isReloadingFromDisk = true
        defer { isReloadingFromDisk = false }

        if scheduleChanged {
            self.schedule = payload.schedule
        }
        if entriesChanged {
            self.entries = sortedEntries
        }

        let updatedSchedule = self.schedule
        let today = self.todayEntry
        Task {
            if scheduleChanged {
                await NotificationManager.shared.syncScheduleNotifications(for: updatedSchedule)
            }
            await NotificationManager.shared.syncProgressNotifications(entry: today, schedule: updatedSchedule)
        }
        WatchSyncManager.shared.pushSnapshot()
    }

    private func save() {
        guard let persistenceURL else { return }
        let payload = PersistedPayload(schedule: schedule, entries: entries)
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
