import Foundation

#if os(iOS)
import WatchConnectivity

@MainActor
final class WatchSyncManager: NSObject, WCSessionDelegate {
    static let shared = WatchSyncManager()

    weak var store: TimeTrackerStore?

    private let processedIDsDefaultsKey = "chrona.watch.processedCommandIDs.v1"
    private let maxProcessedCommandIDs = 100
    private var processedCommandOrder: [String] = []
    private var processedCommandIDs: Set<String> = []
    private var pendingPushAfterActivation = false

    private override init() {
        super.init()
        loadProcessedCommandIDs()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
        }
        if session.activationState == .notActivated {
            session.activate()
        }
    }

    func configure(store: TimeTrackerStore) {
        self.store = store
        activate()
        if WCSession.isSupported() && WCSession.default.activationState == .activated {
            pushSnapshot()
        }
    }

    func makeSnapshotPayload(using explicitStore: TimeTrackerStore? = nil) -> [String: Any] {
        self.store?.reloadFromPersistence(pushToWatch: false)
        let activeStore = explicitStore ?? self.store ?? TimeTrackerStore(usePersistence: true)
        let now = Date()
        let today = activeStore.todayEntry
        let eval = activeStore.evaluation(for: today, referenceDate: now)
        let overall = activeStore.overallBalanceSummary()
        let window = activeStore.schedule.window(for: now)

        let dayStatusLabel: String = {
            if today.status != .normal {
                return today.status.title
            }
            if eval.expectedMinutes == 0 && today.punches.isEmpty {
                return String(localized: "Day Off")
            }
            return ""
        }()

        let scheduleLabel = today.status.excusesExpectedHours
            ? today.status.title
            : (window.map {
                "\(TimeFormatter.clock($0.startMinutes)) – \(TimeFormatter.clock($0.endMinutes))"
            } ?? String(localized: "Day Off"))

        var payload: [String: Any] = [
            "dateKey": activeStore.todayKey,
            "expectedMinutes": eval.expectedMinutes,
            "totalBalanceMinutes": overall.totalBalanceMinutes,
            "todayPunches": today.sortedPunches.map(\.minutesFromMidnight),
            "scheduleLabel": scheduleLabel,
            "dayStatusLabel": dayStatusLabel,
            "usePreAssignedBreak": activeStore.schedule.usePreAssignedBreak,
            "updatedAt": now.timeIntervalSince1970
        ]

        if let bs = window?.breakStartMinutes, let be = window?.breakEndMinutes {
            payload["breakStartMinutes"] = bs
            payload["breakEndMinutes"] = be
        }

        return payload
    }

    func pushSnapshot(using explicitStore: TimeTrackerStore? = nil) {
        guard WCSession.isSupported() else { return }
        activate()

        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingPushAfterActivation = true
            return
        }
        guard session.isPaired, session.isWatchAppInstalled else { return }

        pendingPushAfterActivation = false
        let payload = makeSnapshotPayload(using: explicitStore)
        guard !payload.isEmpty else { return }

        try? session.updateApplicationContext(payload)

        if session.isReachable {
            session.sendMessage(["snapshot": payload], replyHandler: nil, errorHandler: nil)
        }
    }

    private func loadProcessedCommandIDs() {
        let saved = UserDefaults.standard.stringArray(forKey: processedIDsDefaultsKey) ?? []
        processedCommandOrder = saved
        processedCommandIDs = Set(saved)
    }

    private func recordProcessedCommandID(_ id: String) {
        guard !processedCommandIDs.contains(id) else { return }
        processedCommandIDs.insert(id)
        processedCommandOrder.append(id)
        if processedCommandOrder.count > maxProcessedCommandIDs {
            let overflow = processedCommandOrder.count - maxProcessedCommandIDs
            let removed = processedCommandOrder.prefix(overflow)
            processedCommandOrder.removeFirst(overflow)
            for oldID in removed {
                processedCommandIDs.remove(oldID)
            }
        }
        UserDefaults.standard.set(processedCommandOrder, forKey: processedIDsDefaultsKey)
    }

    private func applyCommand(_ cmd: [String: Any], on targetStore: TimeTrackerStore) -> Bool {
        guard let action = cmd["action"] as? String else { return false }

        if let commandID = cmd["id"] as? String {
            if processedCommandIDs.contains(commandID) {
                return false
            }
            recordProcessedCommandID(commandID)
        }

        switch action {
        case "addTimeMark":
            if let dateKey = cmd["dateKey"] as? String,
               let minutes = cmd["minutes"] as? Int {
                targetStore.addTimeMark(dateKey: dateKey, minutes: minutes)
            } else {
                targetStore.addTimeMarkNow()
            }
            return true

        case "undoLastMark":
            if let dateKey = cmd["dateKey"] as? String {
                let minutes = cmd["minutes"] as? Int
                targetStore.undoTimeMark(dateKey: dateKey, minutes: minutes)
            } else {
                targetStore.undoLastTodayPunch()
            }
            return true

        default:
            return false
        }
    }

    private func handleIncoming(_ message: [String: Any]) -> [String: Any]? {
        guard let action = message["action"] as? String else { return nil }

        self.store?.reloadFromPersistence(pushToWatch: false)
        let liveStore = self.store ?? TimeTrackerStore(usePersistence: true)
        var didMutate = false

        switch action {
        case "syncBatch":
            if let commands = message["commands"] as? [[String: Any]] {
                for command in commands {
                    if applyCommand(command, on: liveStore) {
                        didMutate = true
                    }
                }
            }
            if didMutate {
                pushSnapshot(using: liveStore)
            }
            return makeSnapshotPayload(using: liveStore)

        case "addTimeMark", "undoLastMark":
            if applyCommand(message, on: liveStore) {
                didMutate = true
            }
            if didMutate {
                pushSnapshot(using: liveStore)
            }
            return makeSnapshotPayload(using: liveStore)

        case "requestSnapshot":
            return makeSnapshotPayload(using: liveStore)

        default:
            return nil
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if activationState == .activated {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if self.pendingPushAfterActivation || self.store != nil {
                        self.pushSnapshot()
                    }
                }
            }
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        if session.isPaired && session.isWatchAppInstalled {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.pushSnapshot()
                }
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.pushSnapshot()
                }
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                _ = self.handleIncoming(message)
            }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let reply = self.handleIncoming(message) ?? self.makeSnapshotPayload()
                replyHandler(reply)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                _ = self.handleIncoming(userInfo)
            }
        }
    }
}
#else
@MainActor
final class WatchSyncManager {
    static let shared = WatchSyncManager()
    func activate() {}
    func configure(store: TimeTrackerStore) {}
    func pushSnapshot(using explicitStore: TimeTrackerStore? = nil) {}
}
#endif
