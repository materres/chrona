import Foundation
import Observation
import WatchConnectivity

struct WatchSlotInfo: Equatable {
    let index: Int
    let isClockIn: Bool
    let title: String
    let symbolName: String

    static func nextAction(afterCount count: Int) -> WatchSlotInfo {
        let isClockIn = count % 2 == 0
        let pairNumber = (count / 2) + 1

        switch count {
        case 0:
            return WatchSlotInfo(index: 0, isClockIn: true, title: String(localized: "Clock In"), symbolName: "sunrise.fill")
        case 1:
            return WatchSlotInfo(index: 1, isClockIn: false, title: String(localized: "Break / Out"), symbolName: "cup.and.saucer.fill")
        case 2:
            return WatchSlotInfo(index: 2, isClockIn: true, title: String(localized: "Resume"), symbolName: "arrow.uturn.forward.circle.fill")
        case 3:
            return WatchSlotInfo(index: 3, isClockIn: false, title: String(localized: "Clock Out"), symbolName: "sunset.fill")
        default:
            return WatchSlotInfo(
                index: count,
                isClockIn: isClockIn,
                title: isClockIn ? String(localized: "In \(pairNumber)") : String(localized: "Out \(pairNumber)"),
                symbolName: isClockIn ? "arrow.uturn.forward.circle.fill" : "sunset.fill"
            )
        }
    }

    static func describe(index: Int, totalCount: Int) -> WatchSlotInfo {
        let isClockIn = index % 2 == 0
        let pairNumber = (index / 2) + 1

        if totalCount <= 4 {
            switch index {
            case 0: return WatchSlotInfo(index: 0, isClockIn: true, title: String(localized: "Clock In"), symbolName: "sunrise.fill")
            case 1:
                let isFinal = totalCount == 2
                return WatchSlotInfo(
                    index: 1,
                    isClockIn: false,
                    title: isFinal ? String(localized: "Clock Out") : String(localized: "Break Start"),
                    symbolName: isFinal ? "sunset.fill" : "cup.and.saucer.fill"
                )
            case 2: return WatchSlotInfo(index: 2, isClockIn: true, title: String(localized: "Break End"), symbolName: "arrow.uturn.forward.circle.fill")
            case 3: return WatchSlotInfo(index: 3, isClockIn: false, title: String(localized: "Clock Out"), symbolName: "sunset.fill")
            default: break
            }
        }

        return WatchSlotInfo(
            index: index,
            isClockIn: isClockIn,
            title: isClockIn ? String(localized: "In \(pairNumber)") : String(localized: "Out \(pairNumber)"),
            symbolName: isClockIn ? "arrow.uturn.forward.circle.fill" : "cup.and.saucer.fill"
        )
    }
}

enum WatchTimeFormat {
    static func clock(_ totalMinutes: Int) -> String {
        let normalized = ((totalMinutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    static func compactDuration(_ totalMinutes: Int) -> String {
        let absMin = abs(totalMinutes)
        return String(format: "%02d:%02d", absMin / 60, absMin % 60)
    }

    static func signedDuration(_ totalMinutes: Int) -> String {
        if totalMinutes == 0 { return "00:00" }
        let sign = totalMinutes > 0 ? "+" : "-"
        return "\(sign)\(compactDuration(abs(totalMinutes)))"
    }

    static func minutes(from date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    static func dateKey(from date: Date = Date(), calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }
}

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
    var dateKey: String = WatchTimeFormat.dateKey()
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

    private let defaultsKey = "chrona.watch.snapshot.v1"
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
        store.todayPunches = [9 * 60, 12 * 60, 13 * 60]
        store.expectedMinutes = 8 * 60
        store.totalBalanceMinutes = 173
        store.scheduleLabel = "09:00 – 18:00"
        store.dayStatusLabel = ""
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

    var isClockedIn: Bool {
        todayPunches.count % 2 == 1
    }

    var isPaused: Bool {
        todayPunches.count >= 2 && todayPunches.count % 2 == 0
    }

    var nextAction: WatchSlotInfo {
        WatchSlotInfo.nextAction(afterCount: todayPunches.count)
    }

    func workedMinutes(at date: Date) -> Int {
        let refMinutes = WatchTimeFormat.minutes(from: date)
        var total = 0
        var idx = 0
        let sorted = todayPunches.sorted()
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

    func progress(at date: Date) -> Double {
        guard expectedMinutes > 0 else { return workedMinutes(at: date) > 0 ? 1 : 0 }
        return min(max(Double(workedMinutes(at: date)) / Double(expectedMinutes), 0), 1)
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
        let nowMinutes = WatchTimeFormat.minutes(from: Date())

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

        let optimisticMessage = String(localized: "Marked \(WatchTimeFormat.clock(adjusted))")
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
        let currentKey = WatchTimeFormat.dateKey()
        if dateKey != currentKey {
            dateKey = currentKey
            todayPunches = []
            dayStatusLabel = ""
            saveCache()
        }
    }

    private func saveCache() {
        var dict: [String: Any] = [
            "dateKey": dateKey,
            "expectedMinutes": expectedMinutes,
            "totalBalanceMinutes": totalBalanceMinutes,
            "todayPunches": todayPunches,
            "scheduleLabel": scheduleLabel,
            "dayStatusLabel": dayStatusLabel,
            "usePreAssignedBreak": usePreAssignedBreak,
            "updatedAt": lastSnapshotUpdatedAt
        ]
        if let breakStartMinutes {
            dict["breakStartMinutes"] = breakStartMinutes
        }
        if let breakEndMinutes {
            dict["breakEndMinutes"] = breakEndMinutes
        }
        UserDefaults.standard.set(dict, forKey: defaultsKey)
    }

    private func loadCache() {
        guard let dict = UserDefaults.standard.dictionary(forKey: defaultsKey) else { return }
        applySnapshot(dict, force: true)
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
