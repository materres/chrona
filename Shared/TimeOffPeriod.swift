import Foundation

nonisolated enum TimeOffKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case vacation
    case shutdown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vacation: "Vacation"
        case .shutdown: "Shutdown"
        }
    }

    var portugueseLabel: String {
        switch self {
        case .vacation: "Férias"
        case .shutdown: "Recesso / Coletivas"
        }
    }

    var symbolName: String {
        switch self {
        case .vacation: "beach.umbrella.fill"
        case .shutdown: "building.2.crop.circle.fill"
        }
    }

    var dayStatus: DayStatus {
        switch self {
        case .vacation: .vacation
        case .shutdown: .shutdown
        }
    }
}

nonisolated struct TimeOffPeriod: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var kind: TimeOffKind
    /// Inclusive calendar start key formatted as "yyyy-MM-dd".
    var startDateKey: String
    /// Inclusive calendar end key formatted as "yyyy-MM-dd".
    var endDateKey: String
    var notes: String

    init(
        id: UUID = UUID(),
        kind: TimeOffKind,
        startDateKey: String,
        endDateKey: String,
        notes: String = ""
    ) {
        self.id = id
        self.kind = kind
        if startDateKey <= endDateKey {
            self.startDateKey = startDateKey
            self.endDateKey = endDateKey
        } else {
            self.startDateKey = endDateKey
            self.endDateKey = startDateKey
        }
        self.notes = notes
    }

    init(
        id: UUID = UUID(),
        kind: TimeOffKind,
        startDate: Date,
        endDate: Date,
        notes: String = "",
        calendar: Calendar = .current
    ) {
        self.init(
            id: id,
            kind: kind,
            startDateKey: DateKey.string(from: startDate, calendar: calendar),
            endDateKey: DateKey.string(from: endDate, calendar: calendar),
            notes: notes
        )
    }

    var startDate: Date {
        DateKey.date(from: startDateKey) ?? Date()
    }

    var endDate: Date {
        DateKey.date(from: endDateKey) ?? startDate
    }

    func contains(dateKey: String) -> Bool {
        dateKey >= startDateKey && dateKey <= endDateKey
    }

    func contains(date: Date, calendar: Calendar = .current) -> Bool {
        contains(dateKey: DateKey.string(from: date, calendar: calendar))
    }

    func overlaps(startKey: String, endKey: String) -> Bool {
        startDateKey <= endKey && endDateKey >= startKey
    }

    func dayCount(calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        let diff = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        return max(1, diff + 1)
    }

    func workingDayCount(schedule: WorkSchedule, calendar: Calendar = .current) -> Int {
        let totalDays = dayCount(calendar: calendar)
        let start = calendar.startOfDay(for: startDate)
        var count = 0
        for offset in 0..<totalDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            if schedule.workingWeekdays.contains(weekday) {
                count += 1
            }
        }
        return count
    }

    func formattedRange(calendar: Calendar = .current) -> String {
        let start = startDate
        let end = endDate
        if startDateKey == endDateKey {
            return start.formatted(.dateTime.month(.abbreviated).day().year())
        }
        let startYear = calendar.component(.year, from: start)
        let endYear = calendar.component(.year, from: end)
        if startYear == endYear {
            let s = start.formatted(.dateTime.month(.abbreviated).day())
            let e = end.formatted(.dateTime.month(.abbreviated).day().year())
            return "\(s) – \(e)"
        } else {
            let s = start.formatted(.dateTime.month(.abbreviated).day().year())
            let e = end.formatted(.dateTime.month(.abbreviated).day().year())
            return "\(s) – \(e)"
        }
    }
}
