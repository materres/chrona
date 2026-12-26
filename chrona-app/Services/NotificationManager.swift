import Foundation
import Observation
import UserNotifications

nonisolated enum ScheduleAlertKind: String, CaseIterable, Sendable {
    case start
    case breakStart
    case breakEnd
    case end
    case breakTimeReached
    case workedTimeReached

    var title: String {
        switch self {
        case .start: String(localized: "Start Work")
        case .breakStart: String(localized: "Break Start")
        case .breakEnd: String(localized: "Break End")
        case .end: String(localized: "End Work")
        case .breakTimeReached: String(localized: "Break Time Reached")
        case .workedTimeReached: String(localized: "Daily Work Goal Reached")
        }
    }

    func body(timeString: String, targetDurationString: String? = nil) -> String {
        switch self {
        case .start:
            String(localized: "It's \(timeString) — time to start your shift. Use Add Time Mark to clock in.")
        case .breakStart:
            String(localized: "It's \(timeString) — time for your break. Use Add Time Mark to pause your shift.")
        case .breakEnd:
            String(localized: "It's \(timeString) — your break is over. Use Add Time Mark to resume work.")
        case .end:
            String(localized: "It's \(timeString) — end of your scheduled shift. Use Add Time Mark to clock out.")
        case .breakTimeReached:
            if let targetDurationString {
                String(localized: "It's \(timeString) — you've reached your \(targetDurationString) break time. Use Add Time Mark to resume work.")
            } else {
                String(localized: "It's \(timeString) — you've reached your configured break time. Use Add Time Mark to resume work.")
            }
        case .workedTimeReached:
            if let targetDurationString {
                String(localized: "It's \(timeString) — you've completed your \(targetDurationString) workday goal. Use Add Time Mark to clock out.")
            } else {
                String(localized: "It's \(timeString) — you've completed your configured workday hours. Use Add Time Mark to clock out.")
            }
        }
    }
}

nonisolated struct ProgressNotificationTarget: Equatable, Sendable {
    let kind: ScheduleAlertKind
    let fireDate: Date
    let targetDurationMinutes: Int
    let scheduledMinutes: Int
}

@Observable
@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    nonisolated static let categoryIdentifier = "CHRONA_SCHEDULE_ALERT"
    nonisolated static let addTimeMarkActionIdentifier = "CHRONA_ADD_TIME_MARK"
    nonisolated private static let schedulePrefix = "chrona.schedule."
    nonisolated private static let progressPrefix = "chrona.progress."
    nonisolated private static let testIdentifier = "chrona.test.alert"

    var authorizationStatus: UNAuthorizationStatus = .notDetermined
    var scheduledCount: Int = 0
    var nextProgressAlertSummary: String?
    var lastActionMessage: String?
    var isTodaySilenced: Bool = false

    private var scheduleSyncGeneration: Int = 0
    private var progressSyncGeneration: Int = 0
    private var lastSyncedLocaleIdentifier: String = Locale.current.identifier

    /// Weak reference to the live store so foreground/background notification actions immediately update the UI.
    weak var store: TimeTrackerStore?

    private override init() {
        super.init()
    }

    func configure(store: TimeTrackerStore) {
        self.store = store
        self.lastSyncedLocaleIdentifier = Locale.current.identifier
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategoriesIfNeeded()

        Task {
            await refreshStatus()
            if store.schedule.notificationsEnabled && isAuthorized {
                await syncScheduleNotifications(
                    for: store.schedule,
                    timeOffPeriods: store.timeOffPeriods,
                    entries: store.entries
                )
                await syncProgressNotifications(
                    entry: store.todayEntry,
                    schedule: store.schedule,
                    timeOffPeriods: store.timeOffPeriods
                )
            }
        }
    }

    func resyncIfLocaleChanged(for store: TimeTrackerStore) async {
        let currentIdentifier = Locale.current.identifier
        guard currentIdentifier != lastSyncedLocaleIdentifier else { return }
        lastSyncedLocaleIdentifier = currentIdentifier
        registerCategoriesIfNeeded()
        if store.schedule.notificationsEnabled && isAuthorized {
            await syncScheduleNotifications(
                for: store.schedule,
                timeOffPeriods: store.timeOffPeriods,
                entries: store.entries
            )
            await syncProgressNotifications(
                entry: store.todayEntry,
                schedule: store.schedule,
                timeOffPeriods: store.timeOffPeriods
            )
        }
    }

    var isAuthorized: Bool {
        #if os(macOS)
        authorizationStatus == .authorized || authorizationStatus == .provisional
        #else
        authorizationStatus == .authorized || authorizationStatus == .provisional || authorizationStatus == .ephemeral
        #endif
    }

    func registerCategoriesIfNeeded() {
        let icon = UNNotificationActionIcon(systemImageName: "plus.circle.fill")
        let addMarkAction = UNNotificationAction(
            identifier: Self.addTimeMarkActionIdentifier,
            title: String(localized: "Add Time Mark"),
            options: [],
            icon: icon
        )

        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [addMarkAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )

        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    func refreshStatus() async {
        if let store {
            isTodaySilenced = store.isTodaySilenced
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus

        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        scheduledCount = pending.filter { $0.identifier.hasPrefix(Self.schedulePrefix) }.count

        if let nextProgress = pending
            .filter({ $0.identifier.hasPrefix(Self.progressPrefix) })
            .sorted(by: { $0.identifier < $1.identifier })
            .first,
           let trigger = nextProgress.trigger as? UNTimeIntervalNotificationTrigger,
           let fireDate = trigger.nextTriggerDate() {
            let minutes = TimeFormatter.minutes(from: fireDate)
            let kindRaw = nextProgress.content.userInfo["kind"] as? String
            let timeString = TimeFormatter.clock(minutes)
            nextProgressAlertSummary = kindRaw == ScheduleAlertKind.breakTimeReached.rawValue
                ? String(localized: "Break goal at \(timeString)")
                : String(localized: "Work goal at \(timeString)")
        } else {
            nextProgressAlertSummary = nil
        }
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
            await refreshStatus()
            return granted
        } catch {
            await refreshStatus()
            return false
        }
    }

    nonisolated static func isDateSilenced(
        _ date: Date,
        timeOffPeriods: [TimeOffPeriod],
        entries: [WorkEntry],
        calendar: Calendar = .current
    ) -> Bool {
        let key = DateKey.string(from: date, calendar: calendar)
        if timeOffPeriods.contains(where: { $0.contains(dateKey: key) }) {
            return true
        }
        if let entry = entries.first(where: { $0.dateKey == key }), entry.status.silencesNotifications {
            return true
        }
        return false
    }

    nonisolated static func hasUpcomingSilencedDates(
        from now: Date,
        lookaheadDays: Int = 90,
        timeOffPeriods: [TimeOffPeriod],
        entries: [WorkEntry],
        calendar: Calendar = .current
    ) -> Bool {
        let startOfToday = calendar.startOfDay(for: now)
        let horizonDate = calendar.date(byAdding: .day, value: lookaheadDays, to: startOfToday) ?? startOfToday
        let todayKey = DateKey.string(from: startOfToday, calendar: calendar)
        let horizonKey = DateKey.string(from: horizonDate, calendar: calendar)

        if timeOffPeriods.contains(where: { $0.overlaps(startKey: todayKey, endKey: horizonKey) }) {
            return true
        }
        return entries.contains {
            $0.status.silencesNotifications && $0.dateKey >= todayKey && $0.dateKey <= horizonKey
        }
    }

    nonisolated static func computeDatedScheduleTriggers(
        for schedule: WorkSchedule,
        timeOffPeriods: [TimeOffPeriod],
        entries: [WorkEntry],
        now: Date = Date(),
        maxRequests: Int = 56,
        maxLookaheadDays: Int = 120,
        calendar: Calendar = .current
    ) -> [(identifier: String, kind: ScheduleAlertKind, date: Date, scheduledMinutes: Int)] {
        guard schedule.notificationsEnabled, maxRequests > 0 else { return [] }
        let startOfToday = calendar.startOfDay(for: now)
        var results: [(identifier: String, kind: ScheduleAlertKind, date: Date, scheduledMinutes: Int)] = []

        for offset in 0...maxLookaheadDays {
            guard results.count < maxRequests else { break }
            guard let day = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { continue }
            if isDateSilenced(day, timeOffPeriods: timeOffPeriods, entries: entries, calendar: calendar) {
                continue
            }
            let weekday = calendar.component(.weekday, from: day)
            guard let window = schedule.window(forWeekday: weekday) else { continue }

            var events: [(ScheduleAlertKind, Int)] = []
            if schedule.notifyOnStart {
                events.append((.start, window.startMinutes))
            }
            if schedule.notifyOnBreakStart, let bs = window.breakStartMinutes {
                events.append((.breakStart, bs))
            }
            if schedule.notifyOnBreakEnd, let be = window.breakEndMinutes {
                events.append((.breakEnd, be))
            }
            if schedule.notifyOnEnd {
                events.append((.end, window.endMinutes))
            }

            let dateKey = DateKey.string(from: day, calendar: calendar)
            for (kind, totalMinutes) in events {
                guard results.count < maxRequests else { break }
                let normalized = ((totalMinutes % 1440) + 1440) % 1440
                guard let fireDate = calendar.date(byAdding: .minute, value: normalized, to: day),
                      fireDate > now else { continue }
                let identifier = "\(Self.schedulePrefix)\(dateKey).\(kind.rawValue)"
                results.append((identifier: identifier, kind: kind, date: fireDate, scheduledMinutes: normalized))
            }
        }

        return results
    }

    /// Computes dynamic one-shot notifications based on today's recorded marks and configured durations.
    nonisolated static func computeProgressTargets(
        entry: WorkEntry,
        schedule: WorkSchedule,
        timeOffPeriods: [TimeOffPeriod] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ProgressNotificationTarget] {
        guard entry.status == .normal, !entry.status.silencesNotifications else { return [] }
        guard !isDateSilenced(now, timeOffPeriods: timeOffPeriods, entries: [entry], calendar: calendar) else {
            return []
        }
        guard entry.dateKey == DateKey.string(from: now, calendar: calendar) else { return [] }
        guard let window = schedule.window(for: now, calendar: calendar) else { return [] }

        let sorted = entry.sortedPunches
        guard !sorted.isEmpty else { return [] }

        var closedWorkedMinutes = 0
        var idx = 0
        while idx + 1 < sorted.count {
            let start = sorted[idx].minutesFromMidnight
            let end = sorted[idx + 1].minutesFromMidnight
            if end > start {
                closedWorkedMinutes += (end - start)
            }
            idx += 2
        }

        var closedBreakMinutes = 0
        var gapIdx = 1
        while gapIdx + 1 < sorted.count {
            let breakStart = sorted[gapIdx].minutesFromMidnight
            let breakEnd = sorted[gapIdx + 1].minutesFromMidnight
            if breakEnd > breakStart {
                closedBreakMinutes += (breakEnd - breakStart)
            }
            gapIdx += 2
        }

        let startOfDay = calendar.startOfDay(for: now)
        var targets: [ProgressNotificationTarget] = []

        if sorted.count % 2 == 1 {
            // Currently clocked in: schedule alert when cumulative worked time reaches today's target.
            let targetWorked = window.netMinutes
            if schedule.notifyOnWorkedTimeReached, targetWorked > 0, let openStart = sorted.last?.minutesFromMidnight {
                let remainingWork = targetWorked - closedWorkedMinutes
                if remainingWork > 0 {
                    let scheduledMinutes = openStart + remainingWork
                    if let fireDate = calendar.date(byAdding: .minute, value: scheduledMinutes, to: startOfDay),
                       fireDate > now {
                        targets.append(
                            ProgressNotificationTarget(
                                kind: .workedTimeReached,
                                fireDate: fireDate,
                                targetDurationMinutes: targetWorked,
                                scheduledMinutes: scheduledMinutes
                            )
                        )
                    }
                }
            }
        } else {
            // Currently on break / paused: schedule alert when cumulative break time reaches today's break target.
            // Skip if the user has already reached their full daily worked time target (likely clocked out for the day)
            // or if Art. 74 § 2º pre-assigned break applies to this 2-mark day spanning the scheduled break.
            let targetBreak = window.breakMinutes
            let hasPreAssignedCompletedBreak: Bool = {
                guard schedule.usePreAssignedBreak,
                      sorted.count == 2,
                      let bs = window.breakStartMinutes,
                      let be = window.breakEndMinutes,
                      be > bs else {
                    return false
                }
                return sorted[0].minutesFromMidnight < bs && sorted[1].minutesFromMidnight > be
            }()
            let alreadyFinishedDay = hasPreAssignedCompletedBreak
                || (window.netMinutes > 0 && closedWorkedMinutes >= window.netMinutes)
            if schedule.notifyOnBreakTimeReached,
               targetBreak > 0,
               !alreadyFinishedDay,
               let breakStart = sorted.last?.minutesFromMidnight {
                let remainingBreak = targetBreak - closedBreakMinutes
                if remainingBreak > 0 {
                    let scheduledMinutes = breakStart + remainingBreak
                    if let fireDate = calendar.date(byAdding: .minute, value: scheduledMinutes, to: startOfDay),
                       fireDate > now {
                        targets.append(
                            ProgressNotificationTarget(
                                kind: .breakTimeReached,
                                fireDate: fireDate,
                                targetDurationMinutes: targetBreak,
                                scheduledMinutes: scheduledMinutes
                            )
                        )
                    }
                }
            }
        }

        return targets
    }

    func syncScheduleNotifications(
        for schedule: WorkSchedule,
        timeOffPeriods: [TimeOffPeriod]? = nil,
        entries: [WorkEntry]? = nil
    ) async {
        scheduleSyncGeneration += 1
        let generation = scheduleSyncGeneration

        let periods = timeOffPeriods ?? store?.timeOffPeriods ?? []
        let allEntries = entries ?? store?.entries ?? []
        let now = Date()
        isTodaySilenced = Self.isDateSilenced(now, timeOffPeriods: periods, entries: allEntries)

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard generation == scheduleSyncGeneration else { return }

        let oldIds = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.schedulePrefix) }

        if !oldIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIds)
        }

        guard schedule.notificationsEnabled else {
            scheduledCount = 0
            return
        }

        let settings = await center.notificationSettings()
        guard generation == scheduleSyncGeneration else { return }
        authorizationStatus = settings.authorizationStatus
        guard isAuthorized else {
            scheduledCount = 0
            return
        }

        var createdCount = 0
        let calendar = Calendar.current

        if Self.hasUpcomingSilencedDates(from: now, timeOffPeriods: periods, entries: allEntries, calendar: calendar) {
            let triggers = Self.computeDatedScheduleTriggers(
                for: schedule,
                timeOffPeriods: periods,
                entries: allEntries,
                now: now,
                calendar: calendar
            )

            for item in triggers {
                guard generation == scheduleSyncGeneration else { return }
                let timeString = TimeFormatter.clock(item.scheduledMinutes)

                let content = UNMutableNotificationContent()
                content.title = item.kind.title
                content.body = item.kind.body(timeString: timeString)
                content.sound = .default
                content.categoryIdentifier = Self.categoryIdentifier
                content.userInfo = [
                    "kind": item.kind.rawValue,
                    "scheduledMinutes": item.scheduledMinutes
                ]

                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)

                try? await center.add(request)
                createdCount += 1
            }
        } else {
            for weekday in schedule.workingWeekdays.sorted() {
                guard let window = schedule.window(forWeekday: weekday) else { continue }

                var events: [(ScheduleAlertKind, Int)] = []
                if schedule.notifyOnStart {
                    events.append((.start, window.startMinutes))
                }
                if schedule.notifyOnBreakStart, let bs = window.breakStartMinutes {
                    events.append((.breakStart, bs))
                }
                if schedule.notifyOnBreakEnd, let be = window.breakEndMinutes {
                    events.append((.breakEnd, be))
                }
                if schedule.notifyOnEnd {
                    events.append((.end, window.endMinutes))
                }

                for (kind, totalMinutes) in events {
                    guard generation == scheduleSyncGeneration else { return }

                    let normalized = ((totalMinutes % 1440) + 1440) % 1440
                    let hour = normalized / 60
                    let minute = normalized % 60
                    let timeString = TimeFormatter.clock(normalized)

                    let content = UNMutableNotificationContent()
                    content.title = kind.title
                    content.body = kind.body(timeString: timeString)
                    content.sound = .default
                    content.categoryIdentifier = Self.categoryIdentifier
                    content.userInfo = [
                        "kind": kind.rawValue,
                        "scheduledMinutes": normalized
                    ]

                    var components = DateComponents()
                    components.weekday = weekday
                    components.hour = hour
                    components.minute = minute

                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                    let identifier = "\(Self.schedulePrefix)\(weekday).\(kind.rawValue)"
                    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

                    try? await center.add(request)
                    createdCount += 1
                }
            }
        }

        if generation == scheduleSyncGeneration {
            scheduledCount = createdCount
        }
    }

    func syncProgressNotifications(
        entry: WorkEntry,
        schedule: WorkSchedule,
        timeOffPeriods: [TimeOffPeriod]? = nil,
        now: Date = Date()
    ) async {
        progressSyncGeneration += 1
        let generation = progressSyncGeneration

        let periods = timeOffPeriods ?? store?.timeOffPeriods ?? []
        isTodaySilenced = Self.isDateSilenced(now, timeOffPeriods: periods, entries: store?.entries ?? [entry])

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard generation == progressSyncGeneration else { return }

        let oldIds = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.progressPrefix) }

        if !oldIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIds)
        }

        guard schedule.notificationsEnabled else {
            nextProgressAlertSummary = nil
            return
        }

        let settings = await center.notificationSettings()
        guard generation == progressSyncGeneration else { return }
        authorizationStatus = settings.authorizationStatus
        guard isAuthorized else {
            nextProgressAlertSummary = nil
            return
        }

        let targets = Self.computeProgressTargets(
            entry: entry,
            schedule: schedule,
            timeOffPeriods: periods,
            now: now
        )
        var summary: String?

        for target in targets {
            guard generation == progressSyncGeneration else { return }

            let interval = target.fireDate.timeIntervalSince(now)
            guard interval >= 1 else { continue }

            let normalized = ((target.scheduledMinutes % 1440) + 1440) % 1440
            let timeString = TimeFormatter.clock(normalized)
            let durationString = TimeFormatter.duration(target.targetDurationMinutes)

            let content = UNMutableNotificationContent()
            content.title = target.kind.title
            content.body = target.kind.body(timeString: timeString, targetDurationString: durationString)
            content.sound = .default
            content.categoryIdentifier = Self.categoryIdentifier
            content.userInfo = [
                "kind": target.kind.rawValue,
                "scheduledMinutes": normalized,
                "targetDurationMinutes": target.targetDurationMinutes
            ]

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let identifier = "\(Self.progressPrefix)\(target.kind.rawValue)"
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

            try? await center.add(request)

            summary = target.kind == .breakTimeReached
                ? String(localized: "Break goal at \(timeString)")
                : String(localized: "Work goal at \(timeString)")
        }

        if generation == progressSyncGeneration {
            nextProgressAlertSummary = summary
        }
    }

    func sendTestNotification(delaySeconds: TimeInterval = 5) async -> Bool {
        if !isAuthorized {
            let granted = await requestAuthorization()
            guard granted else { return false }
        }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Journey Schedule Check")
        content.body = String(localized: "Hold or expand this notification to tap \"Add Time Mark\" and record a punch now.")
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = ["kind": ScheduleAlertKind.start.rawValue]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, delaySeconds), repeats: false)
        let request = UNNotificationRequest(identifier: Self.testIdentifier, content: content, trigger: trigger)

        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            return false
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let identifier = notification.request.identifier
        let decide: @Sendable () -> Void = {
            MainActor.assumeIsolated {
                if identifier != Self.testIdentifier, self.store?.isTodaySilenced == true {
                    completionHandler([])
                } else {
                    completionHandler([.banner, .sound, .list])
                }
            }
        }

        if Thread.isMainThread {
            decide()
        } else {
            DispatchQueue.main.async(execute: decide)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionIdentifier = response.actionIdentifier

        let handle: @Sendable () -> Void = {
            MainActor.assumeIsolated {
                if actionIdentifier == Self.addTimeMarkActionIdentifier {
                    let nowMinutes = TimeFormatter.minutes(from: Date())
                    if let liveStore = self.store {
                        liveStore.addTimeMarkNow()
                    } else {
                        // Fallback if the app was cold-launched strictly for the background action.
                        let fallbackStore = TimeTrackerStore(usePersistence: true)
                        fallbackStore.addTimeMarkNow()
                    }
                    self.lastActionMessage = String(localized: "Added time mark at \(TimeFormatter.clock(nowMinutes))")
                }
                // Always invoke UIKit's completion handler on the main thread to avoid
                // `_performBlockAfterCATransactionCommitSynchronizes:` assertions on iOS.
                completionHandler()
            }
        }

        if Thread.isMainThread {
            handle()
        } else {
            DispatchQueue.main.async(execute: handle)
        }
    }
}
