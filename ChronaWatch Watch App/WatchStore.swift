import Foundation
import Observation
import WatchConnectivity
import WidgetKit

private nonisolated struct PendingWatchCommand: Codable, Equatable, Sendable {
    let id: String
    let action: String
    let dateKey: String
    let minutes: Int?
    let createdAt: TimeInterval

    var dictionary: [String: Any] {
        var dict: [String: Any] = [
            "id": id,
            "action": action,
            "dateKey": dateKey,
            "createdAt": createdAt
        ]
        if let minutes {
            dict["minutes"] = minutes
        }
        return dict
    }
}

@Observable
@MainActor
final class WatchStore: NSObject, WCSessionDelegate {
    var dateKey: String = DateKey.string(from: Date())
    var expectedMinutes: Int = 8 * 60
    var totalBalanceMinutes: Int = 0
    var todayPunches: [Int] = []
    var scheduleLabel: String = "09:00 – 18:00"
    var dayStatusLabel: String = ""
    var isReachable: Bool = false
    var isSyncing: Bool = false
    var lastSyncedAt: Date?
    var pendingSyncCount: Int = 0
    var lastStatusMessage: String?

    private var usePreAssignedBreak: Bool = false
    private var breakStartMinutes: Int?
    private var breakEndMinutes: Int?
    private var lastSnapshotUpdatedAt: TimeInterval = 0

    private var pendingCommands: [PendingWatchCommand] = []
    private var needsFollowUpSync: Bool = false
    private var lastAutoSyncAttemptAt: Date = .distantPast
    private var statusClearGeneration: Int = 0

    private let pendingCommandsDefaultsKey = "chrona.watch.pendingCommands.v1"

    override init() {
        super.init()
        loadPendingCommands()
        loadCache()
        rollDayIfNeeded()
        activateSession()
    }

    static func preview() -> WatchStore {
        let store = WatchStore()
        let sample = WatchSnapshotData.sample()
        store.dateKey = sample.dateKey
        store.todayPunches = sample.todayPunches
        store.expectedMinutes = sample.expectedMinutes
        store.totalBalanceMinutes = sample.totalBalanceMinutes
        store.scheduleLabel = sample.scheduleLabel
        store.dayStatusLabel = sample.dayStatusLabel
        store.breakStartMinutes = sample.breakStartMinutes
        store.breakEndMinutes = sample.breakEndMinutes
        store.isReachable = true
        return store
    }

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
        }
        if session.activationState == .notActivated {
            session.activate()
        } else {
            isReachable = session.isReachable
        }
    }

    private var currentSnapshotData: WatchSnapshotData {
        WatchSnapshotData(
            dateKey: dateKey,
            expectedMinutes: expectedMinutes,
            totalBalanceMinutes: totalBalanceMinutes,
            todayPunches: todayPunches,
            scheduleLabel: scheduleLabel,
            dayStatusLabel: dayStatusLabel,
            usePreAssignedBreak: usePreAssignedBreak,
            breakStartMinutes: breakStartMinutes,
            breakEndMinutes: breakEndMinutes,
            updatedAt: lastSnapshotUpdatedAt
        )
    }

    var isClockedIn: Bool {
        currentSnapshotData.isClockedIn
    }

    var isPaused: Bool {
        currentSnapshotData.isPaused
    }

    var nextAction: PunchSlotInfo {
        currentSnapshotData.nextAction
    }

    func workedMinutes(at date: Date) -> Int {
        currentSnapshotData.workedMinutes(at: date)
    }

    func progress(at date: Date) -> Double {
        currentSnapshotData.progress(at: date)
    }

    func remainingMinutes(at date: Date) -> Int {
        currentSnapshotData.remainingMinutes(at: date)
    }

    func expectedClockOutMinutes(at date: Date) -> Int? {
        currentSnapshotData.expectedClockOutMinutes(at: date)
    }

    // MARK: - Lifecycle & Automatic Sync

    func handleAppBecameActive() {
        rollDayIfNeeded()
        activateSession()
        if WCSession.isSupported() {
            let session = WCSession.default
            isReachable = session.isReachable
            let context = session.receivedApplicationContext
            if !context.isEmpty {
                applySnapshot(context, force: false)
            }
        }
        autoSyncIfNeeded(force: !pendingCommands.isEmpty)
    }

    func periodicForegroundTick() {
        rollDayIfNeeded()
        if isReachable && (!pendingCommands.isEmpty || Date().timeIntervalSince(lastAutoSyncAttemptAt) >= 30) {
            autoSyncIfNeeded(force: false)
        }
    }

    func autoSyncIfNeeded(force: Bool = false) {
        guard WCSession.isSupported() else { return }
        activateSession()
        let session = WCSession.default
        isReachable = session.isReachable
        guard session.isReachable else { return }

        if !force && pendingCommands.isEmpty && Date().timeIntervalSince(lastAutoSyncAttemptAt) < 5 {
            return
        }

        performSync(userInitiated: false, optimisticMessage: nil)
    }

    func requestSync() {
        rollDayIfNeeded()
        guard WCSession.isSupported() else {
            setTransientStatus(String(localized: "iPhone unreachable"))
            return
        }
        activateSession()
        guard WCSession.default.isReachable else {
            isReachable = false
            setTransientStatus(String(localized: "iPhone unreachable"))
            return
        }

        performSync(userInitiated: true, optimisticMessage: nil)
    }

    private func performSync(
        userInitiated: Bool,
        optimisticMessage: String?,
        fallbackTransferCommands: [PendingWatchCommand] = []
    ) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.isReachable else {
            isReachable = false
            enqueueMissingUserInfoTransfers(fallbackTransferCommands, on: session)
            if optimisticMessage != nil {
                setTransientStatus(String(localized: "Queued for iPhone"))
            } else if userInitiated {
                setTransientStatus(String(localized: "iPhone unreachable"))
            }
            return
        }

        if isSyncing {
            needsFollowUpSync = true
            enqueueMissingUserInfoTransfers(fallbackTransferCommands, on: session)
            if let optimisticMessage {
                setTransientStatus(optimisticMessage)
            }
            return
        }

        isSyncing = true
        lastAutoSyncAttemptAt = Date()

        let commandsToFlush = pendingCommands
        let flushedIDs = Set(commandsToFlush.map(\.id))
        let message: [String: Any]
        if commandsToFlush.isEmpty {
            message = ["action": "requestSnapshot"]
        } else {
            message = [
                "action": "syncBatch",
                "commands": commandsToFlush.map(\.dictionary)
            ]
        }

        session.sendMessage(message) { reply in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.removePendingCommands(ids: flushedIDs)
                    self.cancelOutstandingTransfers(ids: flushedIDs)
                    self.applySnapshot(reply, force: true)
                    self.lastSyncedAt = Date()
                    self.isSyncing = false

                    if let optimisticMessage {
                        self.setTransientStatus(String(localized: "Synced • \(optimisticMessage)"))
                    } else if userInitiated {
                        self.setTransientStatus(String(localized: "Synced"))
                    }

                    if self.needsFollowUpSync {
                        self.needsFollowUpSync = false
                        self.autoSyncIfNeeded(force: true)
                    }
                }
            }
        } errorHandler: { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.isSyncing = false
                    self.isReachable = WCSession.default.isReachable
                    self.enqueueMissingUserInfoTransfers(fallbackTransferCommands, on: WCSession.default)

                    if optimisticMessage != nil {
                        self.setTransientStatus(String(localized: "Queued for iPhone"))
                    } else if userInitiated {
                        self.setTransientStatus(String(localized: "Sync failed"))
                    }
                }
            }
        }
    }

    // MARK: - Actions

    func quickPunchNow() {
        rollDayIfNeeded()
        let nowMinutes = TimeFormatter.minutes(from: Date())

        let adjusted: Int
        if let last = todayPunches.last, nowMinutes < last && (last - nowMinutes) > 360 {
            adjusted = nowMinutes + 1440
        } else {
            adjusted = nowMinutes
        }

        if !todayPunches.contains(adjusted) {
            todayPunches.append(adjusted)
            todayPunches.sort()
            saveCache()
        }

        let cmd = PendingWatchCommand(
            id: UUID().uuidString,
            action: "addTimeMark",
            dateKey: dateKey,
            minutes: adjusted,
            createdAt: Date().timeIntervalSince1970
        )
        appendPendingCommand(cmd)

        let optimisticMessage = String(localized: "Marked \(TimeFormatter.clock(adjusted))")
        if WCSession.isSupported() && WCSession.default.isReachable {
            performSync(
                userInitiated: true,
                optimisticMessage: optimisticMessage,
                fallbackTransferCommands: [cmd]
            )
        } else {
            if WCSession.isSupported() {
                WCSession.default.transferUserInfo(cmd.dictionary)
                setTransientStatus(String(localized: "Queued for iPhone"))
            } else {
                setTransientStatus(optimisticMessage)
            }
        }
    }

    func undoLastMark() {
        guard let removedMinutes = todayPunches.popLast() else { return }
        saveCache()

        let cmd = PendingWatchCommand(
            id: UUID().uuidString,
            action: "undoLastMark",
            dateKey: dateKey,
            minutes: removedMinutes,
            createdAt: Date().timeIntervalSince1970
        )
        appendPendingCommand(cmd)

        let optimisticMessage = String(localized: "Last mark undone")
        if WCSession.isSupported() && WCSession.default.isReachable {
            performSync(
                userInitiated: true,
                optimisticMessage: optimisticMessage,
                fallbackTransferCommands: [cmd]
            )
        } else {
            if WCSession.isSupported() {
                WCSession.default.transferUserInfo(cmd.dictionary)
                setTransientStatus(String(localized: "Queued for iPhone"))
            } else {
                setTransientStatus(optimisticMessage)
            }
        }
    }

    // MARK: - Pending Queue Helpers

    private func appendPendingCommand(_ command: PendingWatchCommand) {
        pendingCommands.append(command)
        pendingSyncCount = pendingCommands.count
        savePendingCommands()
    }

    private func removePendingCommands(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        pendingCommands.removeAll { ids.contains($0.id) }
        pendingSyncCount = pendingCommands.count
        savePendingCommands()
    }

    private func savePendingCommands() {
        if let data = try? JSONEncoder().encode(pendingCommands) {
            UserDefaults.standard.set(data, forKey: pendingCommandsDefaultsKey)
        }
    }

    private func loadPendingCommands() {
        guard let data = UserDefaults.standard.data(forKey: pendingCommandsDefaultsKey),
              let saved = try? JSONDecoder().decode([PendingWatchCommand].self, from: data) else {
            pendingCommands = []
            pendingSyncCount = 0
            return
        }
        pendingCommands = saved
        pendingSyncCount = saved.count
    }

    private func cancelOutstandingTransfers(ids: Set<String>) {
        guard !ids.isEmpty, WCSession.isSupported() else { return }
        for transfer in WCSession.default.outstandingUserInfoTransfers {
            if let id = transfer.userInfo["id"] as? String, ids.contains(id) {
                transfer.cancel()
            }
        }
    }

    private func enqueueMissingUserInfoTransfers(_ commands: [PendingWatchCommand], on session: WCSession) {
        guard !commands.isEmpty else { return }
        let existingIDs = Set(session.outstandingUserInfoTransfers.compactMap { $0.userInfo["id"] as? String })
        for cmd in commands where !existingIDs.contains(cmd.id) {
            session.transferUserInfo(cmd.dictionary)
        }
    }

    private func setTransientStatus(_ message: String?, durationSeconds: Double = 4.0) {
        statusClearGeneration += 1
        let generation = statusClearGeneration
        lastStatusMessage = message
        guard message != nil else { return }

        Task {
            try? await Task.sleep(for: .seconds(durationSeconds))
            if self.statusClearGeneration == generation {
                self.lastStatusMessage = nil
            }
        }
    }

    // MARK: - Snapshot & Cache

    private func applySnapshot(_ dict: [String: Any], force: Bool = false) {
        guard !dict.isEmpty else { return }

        let incomingDate = dict["dateKey"] as? String
        let incomingUpdatedAt = dict["updatedAt"] as? TimeInterval

        if !force,
           let incomingUpdatedAt,
           lastSnapshotUpdatedAt > 0,
           incomingUpdatedAt <= lastSnapshotUpdatedAt,
           (incomingDate == nil || incomingDate == dateKey) {
            return
        }

        if let incomingDate {
            dateKey = incomingDate
        }
        if let expected = dict["expectedMinutes"] as? Int {
            expectedMinutes = expected
        }
        if let balance = dict["totalBalanceMinutes"] as? Int {
            totalBalanceMinutes = balance
        }
        if let punches = dict["todayPunches"] as? [Int] {
            var merged = punches.sorted()
            // Re-apply unconfirmed local actions for today so offline punches never flicker away before flush completes.
            for cmd in pendingCommands where cmd.dateKey == dateKey {
                if cmd.action == "addTimeMark", let mins = cmd.minutes, !merged.contains(mins) {
                    merged.append(mins)
                    merged.sort()
                } else if cmd.action == "undoLastMark" {
                    if let mins = cmd.minutes, let idx = merged.lastIndex(of: mins) {
                        merged.remove(at: idx)
                    } else if !merged.isEmpty {
                        merged.removeLast()
                    }
                }
            }
            todayPunches = merged
        }
        if let label = dict["scheduleLabel"] as? String {
            scheduleLabel = label
        }
        if let statusLabel = dict["dayStatusLabel"] as? String {
            dayStatusLabel = statusLabel
        }
        if let preAssigned = dict["usePreAssignedBreak"] as? Bool {
            usePreAssignedBreak = preAssigned
        }
        breakStartMinutes = dict["breakStartMinutes"] as? Int
        breakEndMinutes = dict["breakEndMinutes"] as? Int

        if let incomingUpdatedAt {
            lastSnapshotUpdatedAt = incomingUpdatedAt
        }
        saveCache()
    }

    private func rollDayIfNeeded() {
        let currentKey = DateKey.string(from: Date())
        if dateKey != currentKey {
            dateKey = currentKey
            todayPunches = []
            dayStatusLabel = ""
            saveCache()
        }
    }

    private func saveCache() {
        WatchSnapshotStore.save(currentSnapshotData)
        WidgetCenter.shared.reloadTimelines(ofKind: ChronaWidgetConstants.watchWidgetKind)
    }

    private func loadCache() {
        let cached = WatchSnapshotStore.load()
        dateKey = cached.dateKey
        expectedMinutes = cached.expectedMinutes
        totalBalanceMinutes = cached.totalBalanceMinutes
        todayPunches = cached.sortedPunches
        scheduleLabel = cached.scheduleLabel
        dayStatusLabel = cached.dayStatusLabel
        usePreAssignedBreak = cached.usePreAssignedBreak
        breakStartMinutes = cached.breakStartMinutes
        breakEndMinutes = cached.breakEndMinutes
        lastSnapshotUpdatedAt = cached.updatedAt
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let reachable = session.isReachable
        let context = session.receivedApplicationContext
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.isReachable = reachable
                if !context.isEmpty {
                    self.applySnapshot(context, force: false)
                }
                if reachable {
                    self.autoSyncIfNeeded(force: true)
                }
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.isReachable = reachable
                if reachable {
                    self.autoSyncIfNeeded(force: true)
                }
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.applySnapshot(applicationContext, force: false)
                self.lastSyncedAt = Date()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let snapshot = (message["snapshot"] as? [String: Any]) ?? message
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.applySnapshot(snapshot, force: false)
                self.lastSyncedAt = Date()
            }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let snapshot = (message["snapshot"] as? [String: Any]) ?? message
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.applySnapshot(snapshot, force: false)
                self.lastSyncedAt = Date()
                replyHandler([:])
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let snapshot = (userInfo["snapshot"] as? [String: Any]) ?? userInfo
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.applySnapshot(snapshot, force: false)
                self.lastSyncedAt = Date()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error == nil, let id = userInfoTransfer.userInfo["id"] as? String else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.removePendingCommands(ids: [id])
                self.autoSyncIfNeeded(force: true)
            }
        }
    }
}
