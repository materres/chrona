import SwiftUI
import UserNotifications

@main
struct MyApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = NotificationManager.shared
        NotificationManager.shared.registerCategoriesIfNeeded()
        WatchSyncManager.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .defaultSize(width: 1020, height: 740)
        #endif
    }
}
