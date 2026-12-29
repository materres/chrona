import Foundation

nonisolated struct WatchSnapshotData: Codable, Equatable, Sendable {
    var dateKey: String
    var expectedMinutes: Int
    var totalBalanceMinutes: Int
    var todayPunches: [Int]
    var scheduleLabel: String
    var dayStatusLabel: String
    var usePreAssignedBreak: Bool
    var breakStartMinutes: Int?
    var breakEndMinutes: Int?
    var updatedAt: TimeInterval

    static func empty(for date: Date = Date(), calendar: Calendar = .current) -> WatchSnapshotData {
        WatchSnapshotData(
            dateKey: DateKey.string(from: date, calendar: calendar),
            expectedMinutes: 8 * 60,
            totalBalanceMinutes: 0,
            todayPunches: [],
            scheduleLabel: "09:00 – 18:00",
            dayStatusLabel: "",
            usePreAssignedBreak: false,
            breakStartMinutes: nil,
            breakEndMinutes: nil,
            updatedAt: 0
        )
    }

    static func sample(for date: Date = Date(), calendar: Calendar = .current) -> WatchSnapshotData {
        WatchSnapshotData(
            dateKey: DateKey.string(from: date, calendar: calendar),
            expectedMinutes: 8 * 60,
            totalBalanceMinutes: 173,
            todayPunches: [9 * 60, 12 * 60, 13 * 60 + 4],
            scheduleLabel: "09:00 – 18:00",
            dayStatusLabel: "",
            usePreAssignedBreak: false,
            breakStartMinutes: 12 * 60,
            breakEndMinutes: 13 * 60,
            updatedAt: date.timeIntervalSince1970
        )
    }

    var sortedPunches: [Int] {
        todayPunches.sorted()
    }

    var isClockedIn: Bool {
        todayPunches.count % 2 == 1
    }

    var isPaused: Bool {
        todayPunches.count >= 2 && todayPunches.count % 2 == 0
    }

    var nextAction: PunchSlotInfo {
        PunchSlotInfo.nextAction(afterCount: todayPunches.count)
    }

    func workedMinutes(at date: Date, calendar: Calendar = .current) -> Int {
        let refMinutes = TimeFormatter.minutes(from: date, calendar: calendar)
        var total = 0
        var idx = 0
        let sorted = sortedPunches
        while idx < sorted.count {
            let start = sorted[idx]
            if idx + 1 < sorted.count {
                total += max(0, sorted[idx + 1] - start)
            } else {
                let effectiveRef = (refMinutes < start && (start - refMinutes) > 360)
                    ? refMinutes + 1440
                    : refMinutes
                if effectiveRef > start {
                    total += (effectiveRef - start)
                }
            }
            idx += 2
        }

        if sorted.count == 2,
           usePreAssignedBreak,
           let bs = breakStartMinutes,
           let be = breakEndMinutes,
           be > bs,
           sorted[0] <= bs,
           sorted[1] >= be {
            total = max(0, total - (be - bs))
        }

        return total
    }

    func progress(at date: Date, calendar: Calendar = .current) -> Double {
        let worked = workedMinutes(at: date, calendar: calendar)
        guard expectedMinutes > 0 else { return worked > 0 ? 1 : 0 }
        return min(max(Double(worked) / Double(expectedMinutes), 0), 1)
    }

    func remainingMinutes(at date: Date, calendar: Calendar = .current) -> Int {
        guard expectedMinutes > 0 else { return 0 }
        return max(0, expectedMinutes - workedMinutes(at: date, calendar: calendar))
    }

    func expectedClockOutMinutes(at date: Date, calendar: Calendar = .current) -> Int? {
        let sorted = sortedPunches
        guard isClockedIn, expectedMinutes > 0, let openStart = sorted.last else {
            return nil
        }

        var closedWorked = 0
        var totalBreak = 0
        var idx = 0
        while idx + 1 < sorted.count {
            let inMin = sorted[idx]
            let outMin = sorted[idx + 1]
            closedWorked += max(0, outMin - inMin)
            if idx + 2 < sorted.count {
                let nextIn = sorted[idx + 2]
                totalBreak += max(0, nextIn - outMin)
            }
            idx += 2
        }

        let remainingWork = max(0, expectedMinutes - closedWorked)
        let plannedBreak: Int
        if let bs = breakStartMinutes, let be = breakEndMinutes, be > bs {
            plannedBreak = be - bs
        } else {
            plannedBreak = 0
        }
        let remainingPlannedBreak = max(0, plannedBreak - totalBreak)
        return openStart + remainingWork + remainingPlannedBreak
    }
}

nonisolated enum WatchSnapshotStore {
    private static let snapshotDefaultsKey = "chrona.watch.snapshot.v2"
    private static let legacyDefaultsKey = "chrona.watch.snapshot.v1"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: ChronaWidgetConstants.appGroupID) ?? .standard
    }

    static func load(now: Date = Date(), calendar: Calendar = .current) -> WatchSnapshotData {
        let store = defaults
        var loaded: WatchSnapshotData?

        if let data = store.data(forKey: snapshotDefaultsKey),
           let decoded = try? JSONDecoder().decode(WatchSnapshotData.self, from: data) {
            loaded = decoded
        } else if let legacy = UserDefaults.standard.dictionary(forKey: legacyDefaultsKey) {
            let fallback = WatchSnapshotData(
                dateKey: (legacy["dateKey"] as? String) ?? DateKey.string(from: now, calendar: calendar),
                expectedMinutes: (legacy["expectedMinutes"] as? Int) ?? (8 * 60),
                totalBalanceMinutes: (legacy["totalBalanceMinutes"] as? Int) ?? 0,
                todayPunches: ((legacy["todayPunches"] as? [Int]) ?? []).sorted(),
                scheduleLabel: (legacy["scheduleLabel"] as? String) ?? "09:00 – 18:00",
                dayStatusLabel: (legacy["dayStatusLabel"] as? String) ?? "",
                usePreAssignedBreak: (legacy["usePreAssignedBreak"] as? Bool) ?? false,
                breakStartMinutes: legacy["breakStartMinutes"] as? Int,
                breakEndMinutes: legacy["breakEndMinutes"] as? Int,
                updatedAt: (legacy["updatedAt"] as? TimeInterval) ?? 0
            )
            save(fallback)
            loaded = fallback
        }

        let currentKey = DateKey.string(from: now, calendar: calendar)
        guard var snapshot = loaded else {
            return .empty(for: now, calendar: calendar)
        }

        if snapshot.dateKey != currentKey {
            let nowMinutes = TimeFormatter.minutes(from: now, calendar: calendar)
            let hasOpenOvernightShift: Bool = {
                guard snapshot.isClockedIn, let last = snapshot.sortedPunches.last else { return false }
                return nowMinutes < last && (last - nowMinutes) > 360
            }()
            if !hasOpenOvernightShift {
                snapshot.dateKey = currentKey
                snapshot.todayPunches = []
                snapshot.dayStatusLabel = ""
            }
        }

        return snapshot
    }

    static func save(_ snapshot: WatchSnapshotData) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotDefaultsKey)
        }
    }
}
