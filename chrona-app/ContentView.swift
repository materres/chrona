import SwiftUI

enum AppTab: String, Hashable {
    case today
    case balance
    case history
    case settings
}

struct ContentView: View {
    @State private var store: TimeTrackerStore
    @State private var selectedTab: AppTab = .today
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue

    init(store: TimeTrackerStore? = nil) {
        _store = State(initialValue: store ?? TimeTrackerStore())
    }

    private var appearanceModeBinding: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceModeRaw) ?? .system },
            set: { appearanceModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        let mode = AppearanceMode(rawValue: appearanceModeRaw) ?? .system

        TabView(selection: $selectedTab) {
            Tab("Today", systemImage: "clock.badge.checkmark", value: AppTab.today) {
                TodayView(
                    store: store,
                    appearanceMode: appearanceModeBinding,
                    onOpenBalance: { selectedTab = .balance }
                )
            }

            Tab("Balance", systemImage: "chart.bar.fill", value: AppTab.balance) {
                BalanceView(
                    store: store,
                    appearanceMode: appearanceModeBinding
                )
            }

            Tab("History", systemImage: "list.bullet.rectangle.portrait", value: AppTab.history) {
                HistoryView(
                    store: store,
                    appearanceMode: appearanceModeBinding
                )
            }

            Tab("Settings", systemImage: "slider.horizontal.3", value: AppTab.settings) {
                ScheduleSettingsView(
                    store: store,
                    appearanceMode: appearanceModeBinding
                )
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.appAccent)
        .preferredColorScheme(mode.colorScheme)
    }
}

#Preview("Light") {
    ContentView(store: .preview())
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    ContentView(store: .preview())
        .preferredColorScheme(.dark)
}
