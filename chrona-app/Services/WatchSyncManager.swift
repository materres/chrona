import Foundation

#if os(iOS)
import WatchConnectivity

@MainActor
final class WatchSyncManager: NSObject, WCSessionDelegate {
    static let shared = WatchSyncManager()

    weak var store: TimeTrackerStore?
    private var processedCommandIDs: Set<String> = []

    private override init() {
        super.init()
    }

    func configure(store: TimeTrackerStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
        }
        if session.activationState != .activated {
            session.activate()
        } else {
            pushSnapshot()
        }
    }

    func makeSnapshotPayload() -> [String: Any] {
        guard let store else { return [:] }
        let today = store.todayEntry
        let expected = store.evaluation(for: today, referenceDate: Date()).expectedMinutes
        let overall = store.overallBalanceSummary()
        let window = store.schedule.window(for: Date())
        let scheduleLabel = today.status.excusesExpectedHours
            ? today.status.title
            : (window.map {
                "\(TimeFormatter.clock($0.startMinutes)) – \(TimeFormatter.clock($0.endMinutes))"
            } ?? String(localized: "Day Off"))

        return [
            "dateKey": store.todayKey,
            "expectedMinutes": expected,
            "totalBalanceMinutes": overall.totalBalanceMinutes,
            "todayPunches": today.sortedPunches.map(\.minutesFromMidnight),
            "scheduleLabel": scheduleLabel,
            "updatedAt": Date().timeIntervalSince1970
        ]
    }

    func pushSnapshot() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }

        let payload = makeSnapshotPayload()
        guard !payload.isEmpty else { return }

        try? session.updateApplicationContext(payload)

        if session.isReachable {
            session.sendMessage(["snapshot": payload], replyHandler: nil, errorHandler: nil)
        }
    }

    private func handleIncoming(_ message: [String: Any]) -> [String: Any]? {
        guard let action = message["action"] as? String else { return nil }

        let liveStore = self.store ?? TimeTrackerStore(usePersistence: true)
        if let commandID = message["id"] as? String {
            if processedCommandIDs.contains(commandID) {
                return makeSnapshotPayload()
            }
            processedCommandIDs.insert(commandID)
        }

        switch action {
        case "addTimeMark":
            if let dateKey = message["dateKey"] as? String,
               let minutes = message["minutes"] as? Int {
                liveStore.addTimeMark(dateKey: dateKey, minutes: minutes)
            } else {
                liveStore.addTimeMarkNow()
            }
            pushSnapshot()
            return makeSnapshotPayload()

        case "undoLastMark":
            liveStore.undoLastTodayPunch()
            pushSnapshot()
            return makeSnapshotPayload()

        case "requestSnapshot":
            return makeSnapshotPayload()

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
    func configure(store: TimeTrackerStore) {}
    func pushSnapshot() {}
}
#endif
