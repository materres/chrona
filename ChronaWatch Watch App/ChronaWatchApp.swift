import SwiftUI

@main
struct ChronaWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = WatchStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        store.handleAppBecameActive()
                    }
                }
        }
    }
}
