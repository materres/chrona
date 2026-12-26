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

@Observable
@MainActor
final class WatchStore: NSObject, WCSessionDelegate {
    var dateKey: String = WatchTimeFormat.dateKey()
    var expectedMinutes: Int = 8 * 60
    var totalBalanceMinutes: Int = 0
    var todayPunches: [Int] = []
    var scheduleLabel: String = "09:00 – 18:00"
    var isReachable: Bool = false
    var pendingSyncCount: Int = 0
    var lastStatusMessage: String?

    private let defaultsKey = "chrona.watch.snapshot.v1"

    override init() {
        super.init()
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
        store.isReachable = true
        return store
    }

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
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
            } else if refMinutes > start {
                total += (refMinutes - start)
            }
            idx += 2
        }
        return total
    }

    func progress(at date: Date) -> Double {
        guard expectedMinutes > 0 else { return workedMinutes(at: date) > 0 ? 1 : 0 }
        return min(max(Double(workedMinutes(at: date)) / Double(expectedMinutes), 0), 1)
    }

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

        let payload: [String: Any] = [
            "id": UUID().uuidString,
            "action": "addTimeMark",
            "dateKey": dateKey,
            "minutes": adjusted
        ]

        sendCommand(payload, optimisticMessage: String(localized: "Marked \(WatchTimeFormat.clock(adjusted))"))
    }

    func undoLastMark() {
        guard !todayPunches.isEmpty else { return }
        todayPunches.removeLast()
        saveCache()

        let payload: [String: Any] = [
            "id": UUID().uuidString,
            "action": "undoLastMark"
        ]

        sendCommand(payload, optimisticMessage: String(localized: "Last mark undone"))
    }

    func requestSync() {
        guard WCSession.isSupported(), WCSession.default.isReachable else {
            lastStatusMessage = String(localized: "iPhone unreachable")
            return
        }

        WCSession.default.sendMessage(["action": "requestSnapshot"]) { reply in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.applySnapshot(reply)
                    self.lastStatusMessage = String(localized: "Synced")
                }
            }
        } errorHandler: { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.lastStatusMessage = String(localized: "Sync failed")
                }
            }
        }
    }

    private func sendCommand(_ payload: [String: Any], optimisticMessage: String) {
        guard WCSession.isSupported() else {
            lastStatusMessage = optimisticMessage
            return
        }

        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(payload) { reply in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.applySnapshot(reply)
                        self.pendingSyncCount = max(0, self.pendingSyncCount - 1)
                        self.lastStatusMessage = String(localized: "Synced • \(optimisticMessage)")
                    }
                }
            } errorHandler: { _ in
                session.transferUserInfo(payload)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.pendingSyncCount += 1
                        self.lastStatusMessage = String(localized: "Queued for iPhone")
                    }
                }
            }
        } else {
            session.transferUserInfo(payload)
            pendingSyncCount += 1
            lastStatusMessage = String(localized: "Queued for iPhone")
        }
    }

    private func applySnapshot(_ dict: [String: Any]) {
        if let incomingDate = dict["dateKey"] as? String {
            dateKey = incomingDate
        }
        if let expected = dict["expectedMinutes"] as? Int {
            expectedMinutes = expected
        }
        if let balance = dict["totalBalanceMinutes"] as? Int {
            totalBalanceMinutes = balance
        }
        if let punches = dict["todayPunches"] as? [Int] {
            todayPunches = punches.sorted()
        }
        if let label = dict["scheduleLabel"] as? String {
            scheduleLabel = label
        }
        saveCache()
    }

    private func rollDayIfNeeded() {
        let currentKey = WatchTimeFormat.dateKey()
        if dateKey != currentKey {
            dateKey = currentKey
            todayPunches = []
            saveCache()
        }
    }

    private func saveCache() {
        let dict: [String: Any] = [
            "dateKey": dateKey,
            "expectedMinutes": expectedMinutes,
            "totalBalanceMinutes": totalBalanceMinutes,
            "todayPunches": todayPunches,
            "scheduleLabel": scheduleLabel
        ]
        UserDefaults.standard.set(dict, forKey: defaultsKey)
    }

    private func loadCache() {
        guard let dict = UserDefaults.standard.dictionary(forKey: defaultsKey) else { return }
        applySnapshot(dict)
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
                    self.applySnapshot(context)
                }
                if reachable {
                    self.requestSync()
                }
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.isReachable = reachable
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.applySnapshot(applicationContext)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let snapshot = (message["snapshot"] as? [String: Any]) ?? message
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.applySnapshot(snapshot)
            }
        }
    }
}
