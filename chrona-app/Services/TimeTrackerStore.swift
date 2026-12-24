import Foundation
import Observation

enum BalanceRange: String, CaseIterable, Identifiable {
    case week = "Week"
    case month = "Month"
    case all = "All"

    var id: String { rawValue }
}

private struct PersistedPayload: Codable {
    var schedule: WorkSchedule
    var entries: [WorkEntry]
}

@Observable
@MainActor
final class TimeTrackerStore {
    var schedule: WorkSchedule {
        didSet {
            save()
        }
    }

    var entries: [WorkEntry] {
        didSet {
            save()
        }
    }

    private let persistenceURL: URL?
    private let calendar: Calendar

    init(usePersistence: Bool = true, calendar: Calendar = .current) {
        self.calendar = calendar

        if usePersistence {
            let fileManager = FileManager.default
            if let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                let directory = appSupport.appendingPathComponent("PontoCLT", isDirectory: true)
                try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                self.persistenceURL = directory.appendingPathComponent("state.json")
            } else {
                self.persistenceURL = nil
            }
        } else {
            self.persistenceURL = nil
        }

        if let url = self.persistenceURL,
           let data = try? Data(contentsOf: url),
           let payload = try? JSONDecoder().decode(PersistedPayload.self, from: data) {
            self.schedule = payload.schedule
            self.entries = payload.entries.sorted { $0.dateKey > $1.dateKey }
        } else {
            self.schedule = .defaultCLT8x40
            self.entries = Self.makeSampleEntries(schedule: .defaultCLT8x40, calendar: calendar)
            save()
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
        if let index = entries.firstIndex(where: { $0.dateKey == entry.dateKey }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
        entries.sort { $0.dateKey > $1.dateKey }
    }

    func deleteEntry(dateKey: String) {
        entries.removeAll { $0.dateKey == dateKey }
    }

    func recordPunchNow(_ type: PunchType) {
        let nowMinutes = TimeFormatter.minutes(from: Date(), calendar: calendar)
        var entry = todayEntry
        entry.status = .normal
        entry.setPunch(type, minutes: nowMinutes)
        upsert(entry)
    }

    func undoLastTodayPunch() {
        var entry = todayEntry
        guard let last = entry.sortedPunches.last else { return }
        entry.setPunch(last.type, minutes: nil)
        upsert(entry)
    }

    func previousEntry(before dateKey: String) -> WorkEntry? {
        entries
            .filter { $0.dateKey < dateKey && $0.punch(of: .clockOut) != nil }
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
            "Date,Status,Clock In,Break Start,Break End,Clock Out,Worked,Expected,Balance,Tolerance Applied,Night Minutes,Notes"
        ]

        let ordered = entries.sorted { $0.dateKey < $1.dateKey }
        for entry in ordered {
            let eval = evaluation(for: entry)
            let inStr = entry.punch(of: .clockIn).map { TimeFormatter.clock($0.minutesFromMidnight) } ?? ""
            let bsStr = entry.punch(of: .breakStart).map { TimeFormatter.clock($0.minutesFromMidnight) } ?? ""
            let beStr = entry.punch(of: .breakEnd).map { TimeFormatter.clock($0.minutesFromMidnight) } ?? ""
            let outStr = entry.punch(of: .clockOut).map { TimeFormatter.clock($0.minutesFromMidnight) } ?? ""
            let safeNotes = entry.notes.replacingOccurrences(of: "\"", with: "\"\"")
            lines.append(
                "\(entry.dateKey),\(entry.status.title),\(inStr),\(bsStr),\(beStr),\(outStr),\(TimeFormatter.compactClockDuration(eval.workedMinutes)),\(TimeFormatter.compactClockDuration(eval.expectedMinutes)),\(TimeFormatter.signedDuration(eval.balanceMinutes)),\(eval.toleranceApplied ? "Yes" : "No"),\(eval.nightClockMinutes),\"\(safeNotes)\""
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

    private func save() {
        guard let url = persistenceURL else { return }
        let payload = PersistedPayload(schedule: schedule, entries: entries)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Generates realistic past-2-week CLT work history demonstrating overtime, tolerance, deficits, and a warning.
    private static func makeSampleEntries(schedule: WorkSchedule, calendar: Calendar) -> [WorkEntry] {
        let today = calendar.startOfDay(for: Date())
        var result: [WorkEntry] = []

        // Offsets relative to today (most recent 10 previous workdays)
        let templates: [(inOffset: Int, bsOffset: Int, beOffset: Int, outOffset: Int, note: String)] = [
            (0, 0, 0, 28, "Sprint delivery review"),          // +28m overtime
            (-4, 0, 3, 2, ""),                                 // tolerance window!
            (12, 0, 0, -5, "Doctor appointment morning"),      // -17m deficit
            (-6, 5, 0, 52, "Client deployment window"),        // +63m overtime
            (0, 0, 0, 0, ""),                                  // exact 8h
            (3, -2, 0, 1, ""),                                 // tolerance window!
            (-5, 0, -15, 35, "Short lunch during incident"),   // Art. 71 break warning +55m
            (0, 0, 0, 18, "Code review wrap-up"),              // +18m overtime
            (8, 0, 0, -10, "Traffic delay"),                   // -18m deficit
            (-2, 0, 0, 42, "Quarterly planning")               // +44m overtime
        ]

        var templateIndex = 0
        var dayOffset = 1

        while templateIndex < templates.count && dayOffset < 35 {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: today) else {
                dayOffset += 1
                continue
            }
            let weekday = calendar.component(.weekday, from: date)
            if schedule.workingWeekdays.contains(weekday),
               let window = schedule.window(forWeekday: weekday) {
                let t = templates[templateIndex]
                let key = DateKey.string(from: date, calendar: calendar)
                var punches: [PunchRecord] = [
                    PunchRecord(type: .clockIn, minutesFromMidnight: window.startMinutes + t.inOffset),
                    PunchRecord(type: .clockOut, minutesFromMidnight: window.endMinutes + t.outOffset)
                ]
                if let bs = window.breakStartMinutes, let be = window.breakEndMinutes {
                    punches.append(PunchRecord(type: .breakStart, minutesFromMidnight: bs + t.bsOffset))
                    punches.append(PunchRecord(type: .breakEnd, minutesFromMidnight: be + t.beOffset))
                }
                result.append(WorkEntry(dateKey: key, status: .normal, punches: punches, notes: t.note))
                templateIndex += 1
            }
            dayOffset += 1
        }

        return result.sorted { $0.dateKey > $1.dateKey }
    }
}
