import SwiftUI

@main
struct ChronaWatchApp: App {
    @State private var store = WatchStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}
