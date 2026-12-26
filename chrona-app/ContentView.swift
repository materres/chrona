import SwiftUI

enum AppTab: String, Hashable {
    case today
    case balance
    case history
    case calendar
    case settings
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store: TimeTrackerStore
    @State private var selectedTab: AppTab = .today
    @State private var isLaunching: Bool
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue

    init(store: TimeTrackerStore? = nil, showLaunchScreen: Bool = true) {
        _store = State(initialValue: store ?? TimeTrackerStore())
        _isLaunching = State(initialValue: showLaunchScreen)
    }

    private var appearanceModeBinding: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceModeRaw) ?? .system },
            set: { appearanceModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        let mode = AppearanceMode(rawValue: appearanceModeRaw) ?? .system

        ZStack {
            TabView(selection: $selectedTab) {
                Tab("Today", systemImage: "clock.badge.checkmark", value: AppTab.today) {
                    TodayView(
                        store: store,
                        onOpenBalance: { selectedTab = .balance }
                    )
                }

                Tab("Balance", systemImage: "chart.bar.fill", value: AppTab.balance) {
                    BalanceView(store: store)
                }

                Tab("History", systemImage: "list.bullet.rectangle.portrait", value: AppTab.history) {
                    HistoryView(store: store)
                }

                Tab("Calendar", systemImage: "calendar", value: AppTab.calendar) {
                    TimeOffCalendarView(store: store)
                }

                Tab("Settings", systemImage: "slider.horizontal.3", value: AppTab.settings) {
                    ScheduleSettingsView(
                        store: store,
                        appearanceMode: appearanceModeBinding
                    )
                }
            }
            .tabViewStyle(.sidebarAdaptable)

            if isLaunching {
                LaunchLoadingView()
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 1.02))
                    )
                    .zIndex(1)
            }
        }
        .tint(.appAccent)
        .preferredColorScheme(mode.colorScheme)
        .task {
            NotificationManager.shared.configure(store: store)
            WatchSyncManager.shared.configure(store: store)
            if isLaunching {
                async let statusRefresh: Void = NotificationManager.shared.refreshStatus()
                async let minimumDisplay: Void = {
                    try? await Task.sleep(for: .milliseconds(950))
                }()
                _ = await (statusRefresh, minimumDisplay)
                withAnimation(.easeInOut(duration: 0.35)) {
                    isLaunching = false
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                store.reloadFromPersistence()
                WatchSyncManager.shared.pushSnapshot()
                Task {
                    await NotificationManager.shared.refreshStatus()
                    await NotificationManager.shared.resyncIfLocaleChanged(for: store)
                    if store.schedule.notificationsEnabled {
                        await NotificationManager.shared.syncScheduleNotifications(
                            for: store.schedule,
                            timeOffPeriods: store.timeOffPeriods,
                            entries: store.entries
                        )
                    }
                }
            }
        }
    }
}

#Preview("Light") {
    ContentView(store: .preview(), showLaunchScreen: false)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    ContentView(store: .preview(), showLaunchScreen: false)
        .preferredColorScheme(.dark)
}
