import Foundation
import Observation
import UserNotifications

enum ScheduleAlertKind: String, CaseIterable, Sendable {
    case start
    case breakStart
    case breakEnd
    case end

    var title: String {
        switch self {
        case .start: "Start Work (Entrada)"
        case .breakStart: "Break Start (Intervalo)"
        case .breakEnd: "Break End (Retorno)"
        case .end: "End Work (Saída)"
        }
    }

    func body(timeString: String) -> String {
        switch self {
        case .start:
            "It's \(timeString) — time to start your shift. Use Add Time Mark to clock in."
        case .breakStart:
            "It's \(timeString) — time for your break. Use Add Time Mark to pause your shift."
        case .breakEnd:
            "It's \(timeString) — your break is over. Use Add Time Mark to resume work."
        case .end:
            "It's \(timeString) — end of your scheduled shift. Use Add Time Mark to clock out."
        }
    }
}

@Observable
@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    static let categoryIdentifier = "CHRONA_SCHEDULE_ALERT"
    static let addTimeMarkActionIdentifier = "CHRONA_ADD_TIME_MARK"
    private static let schedulePrefix = "chrona.schedule."
    private static let testIdentifier = "chrona.test.alert"

    var authorizationStatus: UNAuthorizationStatus = .notDetermined
    var scheduledCount: Int = 0
    var lastActionMessage: String?

    /// Weak reference to the live store so foreground/background notification actions immediately update the UI.
    weak var store: TimeTrackerStore?

    private override init() {
        super.init()
    }

    func configure(store: TimeTrackerStore) {
        self.store = store
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategoriesIfNeeded()

        Task {
            await refreshStatus()
            if store.schedule.notificationsEnabled && isAuthorized {
                await syncScheduleNotifications(for: store.schedule)
            }
        }
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .provisional || authorizationStatus == .ephemeral
    }

    func registerCategoriesIfNeeded() {
        let icon = UNNotificationActionIcon(systemImageName: "plus.circle.fill")
        let addMarkAction = UNNotificationAction(
            identifier: Self.addTimeMarkActionIdentifier,
            title: "Add Time Mark (Registrar Ponto)",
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
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus

        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        scheduledCount = pending.filter { $0.identifier.hasPrefix(Self.schedulePrefix) }.count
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

    func syncScheduleNotifications(for schedule: WorkSchedule) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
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

        await refreshStatus()
        guard isAuthorized else {
            scheduledCount = 0
            return
        }

        var createdCount = 0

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

        scheduledCount = createdCount
    }

    func sendTestNotification(delaySeconds: TimeInterval = 5) async -> Bool {
        if !isAuthorized {
            let granted = await requestAuthorization()
            guard granted else { return false }
        }

        let content = UNMutableNotificationContent()
        content.title = "Chrona Schedule Check"
        content.body = "Hold or expand this notification to tap \"Add Time Mark\" and record a punch now."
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
        if Thread.isMainThread {
            completionHandler([.banner, .sound, .list])
        } else {
            DispatchQueue.main.async {
                completionHandler([.banner, .sound, .list])
            }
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
                    self.lastActionMessage = "Added time mark at \(TimeFormatter.clock(nowMinutes))"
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
