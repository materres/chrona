import Foundation

enum PunchType: String, Codable, CaseIterable, Identifiable, Sendable {
    case clockIn
    case breakStart
    case breakEnd
    case clockOut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clockIn: "Clock In"
        case .breakStart: "Break Start"
        case .breakEnd: "Break End"
        case .clockOut: "Clock Out"
        }
    }

    var portugueseHint: String {
        switch self {
        case .clockIn: "Entrada"
        case .breakStart: "Início Intervalo"
        case .breakEnd: "Fim Intervalo"
        case .clockOut: "Saída"
        }
    }

    var symbolName: String {
        switch self {
        case .clockIn: "sunrise.fill"
        case .breakStart: "cup.and.saucer.fill"
        case .breakEnd: "arrow.uturn.forward.circle.fill"
        case .clockOut: "sunset.fill"
        }
    }

    var sortOrder: Int {
        switch self {
        case .clockIn: 0
        case .breakStart: 1
        case .breakEnd: 2
        case .clockOut: 3
        }
    }
}

struct PunchRecord: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var type: PunchType
    /// Minutes from midnight (e.g., 540 = 09:00). Can exceed 1440 for overnight shifts ending after midnight.
    var minutesFromMidnight: Int
}

enum DayStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal
    case holiday
    case compensatoryOff
    case medicalLeave
    case vacation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: "Workday"
        case .holiday: "Holiday"
        case .compensatoryOff: "Comp. Day Off"
        case .medicalLeave: "Medical Leave"
        case .vacation: "Vacation"
        }
    }

    var portugueseLabel: String {
        switch self {
        case .normal: "Jornada Normal"
        case .holiday: "Feriado"
        case .compensatoryOff: "Folga Compensada"
        case .medicalLeave: "Atestado"
        case .vacation: "Férias"
        }
    }

    var symbolName: String {
        switch self {
        case .normal: "briefcase.fill"
        case .holiday: "flag.fill"
        case .compensatoryOff: "sparkles"
        case .medicalLeave: "cross.case.fill"
        case .vacation: "beach.umbrella.fill"
        }
    }

    /// Whether the day waives expected hours (holiday, medical leave, vacation).
    /// Note: compensatoryOff deducts from the hours bank (expected hours stay due unless worked).
    var excusesExpectedHours: Bool {
        switch self {
        case .holiday, .medicalLeave, .vacation: true
        case .normal, .compensatoryOff: false
        }
    }
}

struct WorkEntry: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    /// Stable calendar key formatted as "yyyy-MM-dd".
    var dateKey: String
    var status: DayStatus = .normal
    var punches: [PunchRecord] = []
    var notes: String = ""

    var date: Date {
        DateKey.date(from: dateKey) ?? Date()
    }

    var sortedPunches: [PunchRecord] {
        punches.sorted {
            if $0.type.sortOrder != $1.type.sortOrder {
                return $0.type.sortOrder < $1.type.sortOrder
            }
            return $0.minutesFromMidnight < $1.minutesFromMidnight
        }
    }

    func punch(of type: PunchType) -> PunchRecord? {
        punches.first { $0.type == type }
    }

    mutating func setPunch(_ type: PunchType, minutes: Int?) {
        punches.removeAll { $0.type == type }
        if let minutes {
            punches.append(PunchRecord(type: type, minutesFromMidnight: minutes))
        }
    }

    var nextExpectedPunch: PunchType? {
        if punch(of: .clockIn) == nil { return .clockIn }
        if punch(of: .breakStart) == nil && punch(of: .clockOut) == nil { return .breakStart }
        if punch(of: .breakStart) != nil && punch(of: .breakEnd) == nil && punch(of: .clockOut) == nil { return .breakEnd }
        if punch(of: .clockOut) == nil { return .clockOut }
        return nil
    }

    var isClockedInNow: Bool {
        let hasIn = punch(of: .clockIn) != nil
        let hasOut = punch(of: .clockOut) != nil
        let onBreak = punch(of: .breakStart) != nil && punch(of: .breakEnd) == nil
        return hasIn && !hasOut && !onBreak
    }

    var isOnBreakNow: Bool {
        punch(of: .breakStart) != nil && punch(of: .breakEnd) == nil && punch(of: .clockOut) == nil
    }

    var isComplete: Bool {
        punch(of: .clockIn) != nil && punch(of: .clockOut) != nil
    }
}

enum DateKey {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func date(from key: String) -> Date? {
        formatter.date(from: key)
    }
}
