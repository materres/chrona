import SwiftUI

struct DataManagementSettingsView: View {
    let store: TimeTrackerStore

    @State private var showClearConfirm = false
    @State private var showResetSampleConfirm = false

    var body: some View {
        Form {
            Section {
                Button {
                    showResetSampleConfirm = true
                } label: {
                    Label("Load Sample History", systemImage: "arrow.counterclockwise")
                }
            } header: {
                Text("Sample Data")
            } footer: {
                Text("Replaces your current history with realistic sample CLT workdays for testing and previewing balances.")
            }

            Section {
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label("Clear All Entries", systemImage: "trash")
                }
            } header: {
                Text("Reset")
            } footer: {
                Text("Permanently deletes all recorded workdays and time marks from this device.")
            }
        }
        .formStyle(.grouped)
        .appGroupedScrollBackground()
        .navigationTitle("Sample & Reset Data")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .confirmationDialog(
            "Replace current history with sample CLT entries?",
            isPresented: $showResetSampleConfirm,
            titleVisibility: .visible
        ) {
            Button("Load Sample Data") {
                store.loadSampleData()
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete all recorded workdays?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear All Entries", role: .destructive) {
                store.clearAllEntries()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

#Preview("Sample & Reset Data") {
    NavigationStack {
        DataManagementSettingsView(store: .preview())
    }
}
