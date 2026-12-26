import AppIntents
import Foundation
import WidgetKit

struct PunchTimeMarkIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Register Time Mark"
    nonisolated static let description = IntentDescription(
        "Records a new work time mark at the current time in Journey."
    )
    nonisolated static let openAppWhenRun: Bool = false

    nonisolated func perform() async throws -> some IntentResult {
        _ = SharedPersistence.recordTimeMarkNow()
        WidgetCenter.shared.reloadTimelines(ofKind: ChronaWidgetConstants.widgetKind)
        return .result()
    }
}
