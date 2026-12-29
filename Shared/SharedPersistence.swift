import Foundation

nonisolated enum ChronaWidgetConstants {
    static let appGroupID = "group.com.marcoterrespersonalteam.chronaapp"
    static let widgetKind = "ChronaWorkProgressWidget"
    static let watchWidgetKind = "ChronaWatchProgressWidget"
    static let dataDidChangeNotification = "group.com.marcoterrespersonalteam.chronaapp.dataDidChange"
}

nonisolated struct PersistedPayload: Codable, Sendable {
    var schedule: WorkSchedule
    var entries: [WorkEntry]
    var timeOffPeriods: [TimeOffPeriod] = []

    init(
        schedule: WorkSchedule,
        entries: [WorkEntry],
        timeOffPeriods: [TimeOffPeriod] = []
    ) {
        self.schedule = schedule
        self.entries = entries
        self.timeOffPeriods = timeOffPeriods
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schedule = try container.decode(WorkSchedule.self, forKey: .schedule)
        self.entries = try container.decode([WorkEntry].self, forKey: .entries)
        self.timeOffPeriods = try container.decodeIfPresent([TimeOffPeriod].self, forKey: .timeOffPeriods) ?? []
    }
}

nonisolated enum SharedPersistence {
    static func legacyPersistenceURL(fileManager: FileManager = .default) -> URL? {
        guard let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("PontoCLT", isDirectory: true)
            .appendingPathComponent("state.json")
    }

    static func sharedPersistenceURL(fileManager: FileManager = .default) -> URL? {
        guard let container = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: ChronaWidgetConstants.appGroupID
        ) else {
            return nil
        }
        let directory = container.appendingPathComponent("PontoCLT", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("state.json")
    }

    static func persistenceURL(fileManager: FileManager = .default) -> URL? {
        if let shared = sharedPersistenceURL(fileManager: fileManager) {
            return shared
        }
        guard let legacy = legacyPersistenceURL(fileManager: fileManager) else {
            return nil
        }
        try? fileManager.createDirectory(
            at: legacy.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        return legacy
    }

    static func migrateLegacyIfNeeded(fileManager: FileManager = .default) {
        guard let shared = sharedPersistenceURL(fileManager: fileManager),
              let legacy = legacyPersistenceURL(fileManager: fileManager),
              !fileManager.fileExists(atPath: shared.path),
              fileManager.fileExists(atPath: legacy.path) else {
            return
        }
        try? fileManager.copyItem(at: legacy, to: shared)
    }

    static func load(from explicitURL: URL? = nil) -> PersistedPayload? {
        guard let url = explicitURL ?? persistenceURL() else {
            return nil
        }

        var data: Data?
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            data = try? Data(contentsOf: coordinatedURL)
        }

        if data == nil {
            data = try? Data(contentsOf: url)
        }

        guard let data else { return nil }
        return try? JSONDecoder().decode(PersistedPayload.self, from: data)
    }

    static func save(_ payload: PersistedPayload, to explicitURL: URL? = nil) {
        guard let url = explicitURL ?? persistenceURL(),
              let data = try? JSONEncoder().encode(payload) else {
            return
        }

        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var wrote = false
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
            do {
                try data.write(to: coordinatedURL, options: .atomic)
                wrote = true
            } catch {
                wrote = false
            }
        }

        if !wrote {
            try? data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    static func addTimeMark(
        dateKey: String,
        minutes: Int,
        in payload: inout PersistedPayload
    ) -> PunchRecord {
        var entry: WorkEntry
        if let existing = payload.entries.first(where: { $0.dateKey == dateKey }) {
            entry = existing
        } else {
            entry = WorkEntry(dateKey: dateKey)
        }
        entry.status = .normal

        // Avoid duplicate mark if an offline queue or rapid tap retries the exact same minute.
        if let existing = entry.sortedPunches.first(where: { $0.minutesFromMidnight == minutes }) {
            return existing
        }

        // Handle overnight punch slightly past midnight when the previous mark is late evening.
        let adjustedMinutes: Int
        if let last = entry.sortedPunches.last,
           minutes < last.minutesFromMidnight && (last.minutesFromMidnight - minutes) > 360 {
            adjustedMinutes = minutes + 1440
        } else {
            adjustedMinutes = minutes
        }

        entry.addPunch(minutes: adjustedMinutes)
        entry.punches = entry.sortedPunches
        let added = entry.sortedPunches.last ?? PunchRecord(minutesFromMidnight: adjustedMinutes)

        if let index = payload.entries.firstIndex(where: { $0.dateKey == entry.dateKey }) {
            payload.entries[index] = entry
        } else {
            payload.entries.append(entry)
        }
        payload.entries.sort { $0.dateKey > $1.dateKey }
        return added
    }

    @discardableResult
    static func recordTimeMarkNow(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> PunchRecord {
        var payload = load() ?? PersistedPayload(schedule: .defaultCLT8x40, entries: [])
        let dateKey = DateKey.string(from: now, calendar: calendar)
        let minutes = TimeFormatter.minutes(from: now, calendar: calendar)
        let record = addTimeMark(dateKey: dateKey, minutes: minutes, in: &payload)
        save(payload)
        postDataDidChangeNotification()
        return record
    }

    static func postDataDidChangeNotification() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(ChronaWidgetConstants.dataDidChangeNotification as CFString),
            nil,
            nil,
            true
        )
    }
}
