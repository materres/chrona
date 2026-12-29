import Foundation

/// Legacy role metadata kept for backward compatibility with existing saved records.
/// For modern multi-mark days (2, 4, 6, 8+ marks), alternating chronological position determines
/// whether a punch is Clock In (even index) or Clock Out / Break (odd index).
nonisolated enum PunchType: String, Codable, CaseIterable, Identifiable, Sendable {
    case clockIn
    case breakStart
    case breakEnd
    case clockOut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clockIn: String(localized: "Clock In")
        case .breakStart: String(localized: "Break Start")
        case .breakEnd: String(localized: "Break End")
        case .clockOut: String(localized: "Clock Out")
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

nonisolated struct PunchSlotInfo: Equatable, Sendable {
    let index: Int
    let isClockIn: Bool
    let title: String
    let subtitle: String
    let symbolName: String

    /// Short title suited for compact surfaces like Apple Watch buttons and widgets.
    var compactTitle: String {
        switch index {
        case 0: return String(localized: "Clock In")
        case 1: return String(localized: "Break / Out")
        case 2: return String(localized: "Resume")
        case 3: return String(localized: "Clock Out")
        default:
            let pairNumber = (index / 2) + 1
            return isClockIn ? String(localized: "In \(pairNumber)") : String(localized: "Out \(pairNumber)")
        }
    }

    static func describe(index: Int, totalCount: Int, isDayComplete: Bool = true) -> PunchSlotInfo {
        let isClockIn = index % 2 == 0
        let pairNumber = (index / 2) + 1

        if totalCount <= 4 {
            switch index {
            case 0:
                return PunchSlotInfo(
                    index: index,
                    isClockIn: true,
                    title: String(localized: "Clock In"),
                    subtitle: String(localized: "Start shift"),
                    symbolName: "sunrise.fill"
                )
            case 1:
                if totalCount == 2 && isDayComplete {
                    return PunchSlotInfo(
                        index: index,
                        isClockIn: false,
                        title: String(localized: "Clock Out"),
                        subtitle: String(localized: "Finish shift"),
                        symbolName: "sunset.fill"
                    )
                }
                return PunchSlotInfo(
                    index: index,
                    isClockIn: false,
                    title: String(localized: "Break Start"),
                    subtitle: String(localized: "Pause shift"),
                    symbolName: "cup.and.saucer.fill"
                )
            case 2:
                return PunchSlotInfo(
                    index: index,
                    isClockIn: true,
                    title: String(localized: "Break End"),
                    subtitle: String(localized: "Return from break"),
                    symbolName: "arrow.uturn.forward.circle.fill"
                )
            case 3:
                return PunchSlotInfo(
                    index: index,
                    isClockIn: false,
                    title: String(localized: "Clock Out"),
                    subtitle: String(localized: "Finish shift"),
                    symbolName: "sunset.fill"
                )
            default:
                break
            }
        }

        let isLastOut = !isClockIn && index == totalCount - 1 && isDayComplete
        return PunchSlotInfo(
            index: index,
            isClockIn: isClockIn,
            title: isClockIn ? String(localized: "In \(pairNumber)") : String(localized: "Out \(pairNumber)"),
            subtitle: isClockIn ? String(localized: "Entry \(pairNumber)") : String(localized: "Exit \(pairNumber)"),
            symbolName: isClockIn
                ? (index == 0 ? "sunrise.fill" : "arrow.uturn.forward.circle.fill")
                : (isLastOut ? "sunset.fill" : "cup.and.saucer.fill")
        )
    }

    static func nextAction(afterCount count: Int) -> PunchSlotInfo {
        let index = count
        let isClockIn = index % 2 == 0
        let pairNumber = (index / 2) + 1

        if index < 4 {
            switch index {
            case 0:
                return PunchSlotInfo(
                    index: 0,
                    isClockIn: true,
                    title: String(localized: "Clock In"),
                    subtitle: String(localized: "Start shift"),
                    symbolName: "sunrise.fill"
                )
            case 1:
                return PunchSlotInfo(
                    index: 1,
                    isClockIn: false,
                    title: String(localized: "Break / Out"),
                    subtitle: String(localized: "Pause or finish"),
                    symbolName: "cup.and.saucer.fill"
                )
            case 2:
                return PunchSlotInfo(
                    index: 2,
                    isClockIn: true,
                    title: String(localized: "Break End / In"),
                    subtitle: String(localized: "Return from break"),
                    symbolName: "arrow.uturn.forward.circle.fill"
                )
            case 3:
                return PunchSlotInfo(
                    index: 3,
                    isClockIn: false,
                    title: String(localized: "Clock Out"),
                    subtitle: String(localized: "Finish shift"),
                    symbolName: "sunset.fill"
                )
            default:
                break
            }
        }

        return PunchSlotInfo(
            index: index,
            isClockIn: isClockIn,
            title: isClockIn ? String(localized: "Clock In \(pairNumber)") : String(localized: "Clock Out \(pairNumber)"),
            subtitle: isClockIn ? String(localized: "Entry \(pairNumber)") : String(localized: "Exit \(pairNumber)"),
            symbolName: isClockIn ? "arrow.uturn.forward.circle.fill" : "sunset.fill"
        )
    }
}

nonisolated struct PunchRecord: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    /// Minutes from midnight (e.g., 540 = 09:00). Can exceed 1440 for overnight shifts ending after midnight.
    var minutesFromMidnight: Int
    /// Optional legacy type preserved for backwards-compatible JSON decoding.
    var type: PunchType?

    init(id: UUID = UUID(), minutesFromMidnight: Int, type: PunchType? = nil) {
        self.id = id
        self.minutesFromMidnight = minutesFromMidnight
        self.type = type
    }

    init(id: UUID = UUID(), type: PunchType, minutesFromMidnight: Int) {
        self.id = id
        self.minutesFromMidnight = minutesFromMidnight
        self.type = type
    }

    enum CodingKeys: String, CodingKey {
        case id
        case minutesFromMidnight
        case type
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.minutesFromMidnight = try container.decode(Int.self, forKey: .minutesFromMidnight)
        self.type = try container.decodeIfPresent(PunchType.self, forKey: .type)
    }
}

nonisolated enum DayStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal
    case holiday
    case compensatoryOff
    case medicalLeave
    case vacation
    case shutdown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: String(localized: "Workday")
        case .holiday: String(localized: "Holiday")
        case .compensatoryOff: String(localized: "Comp. Day Off")
        case .medicalLeave: String(localized: "Medical Leave")
        case .vacation: String(localized: "Vacation")
        case .shutdown: String(localized: "Shutdown")
        }
    }

    var symbolName: String {
        switch self {
        case .normal: "briefcase.fill"
        case .holiday: "flag.fill"
        case .compensatoryOff: "sparkles"
        case .medicalLeave: "cross.case.fill"
        case .vacation: "beach.umbrella.fill"
        case .shutdown: "building.2.crop.circle.fill"
        }
    }

    /// Whether the day waives expected hours (holiday, medical leave, vacation, shutdown).
    /// Note: compensatoryOff deducts from the hours bank (expected hours stay due unless worked).
    var excusesExpectedHours: Bool {
        switch self {
        case .holiday, .medicalLeave, .vacation, .shutdown: true
        case .normal, .compensatoryOff: false
        }
    }

    /// Whether scheduled and progress notifications should be silenced on this day.
    var silencesNotifications: Bool {
        switch self {
        case .vacation, .shutdown: true
        case .normal, .holiday, .compensatoryOff, .medicalLeave: false
        }
    }
}

nonisolated struct WorkEntry: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    /// Stable calendar key formatted as "yyyy-MM-dd".
    var dateKey: String
    var status: DayStatus = .normal
    var punches: [PunchRecord] = []
    var notes: String = ""

    var date: Date {
        DateKey.date(from: dateKey) ?? Date()
    }

    /// Punches ordered strictly chronologically. Supports 2, 4, 6, 8, or any number of marks.
    var sortedPunches: [PunchRecord] {
        punches.sorted {
            if $0.minutesFromMidnight != $1.minutesFromMidnight {
                return $0.minutesFromMidnight < $1.minutesFromMidnight
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    /// Convenience accessor for legacy callers. Maps to chronological slots for standard ≤4 mark entries.
    func punch(of type: PunchType) -> PunchRecord? {
        let sorted = sortedPunches
        if let exact = sorted.first(where: { $0.type == type }) {
            return exact
        }
        switch type {
        case .clockIn: return sorted.first
        case .breakStart: return sorted.count >= 3 ? sorted[1] : nil
        case .breakEnd: return sorted.count >= 3 ? sorted[2] : nil
        case .clockOut: return (sorted.count >= 2 && sorted.count % 2 == 0) ? sorted.last : nil
        }
    }

    var firstClockInMinutes: Int? {
        sortedPunches.first?.minutesFromMidnight
    }

    var lastClockOutMinutes: Int? {
        let sorted = sortedPunches
        guard sorted.count >= 2 && sorted.count % 2 == 0 else { return nil }
        return sorted.last?.minutesFromMidnight
    }

    mutating func addPunch(minutes: Int) {
        let slotIndex = punches.count
        let inferredType: PunchType? = {
            switch slotIndex {
            case 0: .clockIn
            case 1: .breakStart
            case 2: .breakEnd
            case 3: .clockOut
            default: nil
            }
        }()
        punches.append(PunchRecord(minutesFromMidnight: minutes, type: inferredType))
    }

    mutating func updatePunch(id: UUID, minutes: Int) {
        guard let index = punches.firstIndex(where: { $0.id == id }) else { return }
        punches[index].minutesFromMidnight = minutes
    }

    mutating func removePunch(id: UUID) {
        punches.removeAll { $0.id == id }
    }

    mutating func removeLastPunch() {
        guard let last = sortedPunches.last else { return }
        punches.removeAll { $0.id == last.id }
    }

    func slotInfo(for punch: PunchRecord) -> PunchSlotInfo {
        let sorted = sortedPunches
        let index = sorted.firstIndex(where: { $0.id == punch.id }) ?? 0
        return PunchSlotInfo.describe(index: index, totalCount: sorted.count, isDayComplete: isComplete)
    }

    var nextPunchSlot: PunchSlotInfo {
        PunchSlotInfo.nextAction(afterCount: sortedPunches.count)
    }

    /// Odd punch count means an open work interval is currently active.
    var isClockedInNow: Bool {
        sortedPunches.count % 2 == 1
    }

    /// Even non-zero punch count (e.g., 2, 4, 6, 8) means the user is currently out / on break between marks.
    var isOnBreakNow: Bool {
        let count = sortedPunches.count
        return count >= 2 && count % 2 == 0
    }

    /// A workday is complete when all marks are paired (even count ≥ 2) or excused by a non-normal status.
    var isComplete: Bool {
        if status != .normal { return true }
        let count = sortedPunches.count
        return count >= 2 && count % 2 == 0
    }
}

nonisolated enum DateKey {
    static func string(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func date(from key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }
}
