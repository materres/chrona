import SwiftUI
import UserNotifications

struct NotificationSettingsView: View {
    let store: TimeTrackerStore

    @State private var testNotificationFeedback: String?
    @State private var notifications = NotificationManager.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: notificationsEnabledBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Schedule Notifications")
                        Text("Get alerted with an \"Add Time Mark\" action button.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if notifications.authorizationStatus == .denied {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.appWarning)
                        Text("Notifications are denied in System Settings. Enable them for Journey to receive alerts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if store.schedule.notificationsEnabled {
                Section {
                    Toggle("Start Time (\(TimeFormatter.clock(store.schedule.startMinutes)))", isOn: boolBinding(\.notifyOnStart))
                    Toggle("Break Start (\(TimeFormatter.clock(store.schedule.breakStartMinutes)))", isOn: boolBinding(\.notifyOnBreakStart))
                    Toggle("Break End (\(TimeFormatter.clock(store.schedule.breakEndMinutes)))", isOn: boolBinding(\.notifyOnBreakEnd))
                    Toggle("End Work (\(TimeFormatter.clock(store.schedule.endMinutes)))", isOn: boolBinding(\.notifyOnEnd))
                } header: {
                    Text("Shift Schedule Alerts")
                } footer: {
                    Text("Schedule alerts repeat on your active working days.")
                }

                Section {
                    Toggle("Break Time Reached (\(TimeFormatter.duration(store.schedule.breakDurationMinutes)))", isOn: boolBinding(\.notifyOnBreakTimeReached))
                    Toggle("Daily Work Goal Reached (\(TimeFormatter.duration(store.schedule.standardDailyMinutes)))", isOn: boolBinding(\.notifyOnWorkedTimeReached))
                } header: {
                    Text("Dynamic Goal Alerts")
                } footer: {
                    Text("Goal alerts dynamically trigger once your recorded break or worked time reaches your daily target. Expand or hold any alert to tap \"Add Time Mark\" without opening the app.")
                }
            }

            Section("Status & Diagnostics") {
                if store.schedule.notificationsEnabled {
                    LabeledContent("Weekly Alerts Scheduled", value: "\(notifications.scheduledCount)")
                        .monospacedDigit()

                    LabeledContent("Silenced Periods") {
                        if store.isTodaySilenced {
                            Text("Silenced today (\(store.timeOffPeriods.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.appSecondaryAccent)
                        } else {
                            Text("\(store.timeOffPeriods.count)")
                                .monospacedDigit()
                        }
                    }

                    if let nextProgress = notifications.nextProgressAlertSummary {
                        LabeledContent("Next Goal Alert", value: nextProgress)
                            .monospacedDigit()
                    }
                }

                Button {
                    Task {
                        let sent = await notifications.sendTestNotification(delaySeconds: 5)
                        testNotificationFeedback = sent
                            ? String(localized: "Test alert scheduled in 5s. Background or pull down to tap \"Add Time Mark\".")
                            : String(localized: "Permission required to send notifications.")
                    }
                } label: {
                    Label("Send Test Notification (5s)", systemImage: "bell.badge.fill")
                }

                if let feedback = testNotificationFeedback {
                    Text(feedback)
                        .font(.caption)
                        .foregroundStyle(Color.appAccent)
                }
            }
        }
        .formStyle(.grouped)
        .appGroupedScrollBackground()
        .navigationTitle("Notifications")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var notificationsEnabledBinding: Binding<Bool> {
        Binding(
            get: { store.schedule.notificationsEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await notifications.requestAuthorization()
                        if granted {
                            store.schedule.notificationsEnabled = true
                            await notifications.syncScheduleNotifications(
                                for: store.schedule,
                                timeOffPeriods: store.timeOffPeriods,
                                entries: store.entries
                            )
                            await notifications.syncProgressNotifications(
                                entry: store.todayEntry,
                                schedule: store.schedule,
                                timeOffPeriods: store.timeOffPeriods
                            )
                        } else {
                            store.schedule.notificationsEnabled = false
                        }
                    }
                } else {
                    store.schedule.notificationsEnabled = false
                    Task {
                        await notifications.syncScheduleNotifications(
                            for: store.schedule,
                            timeOffPeriods: store.timeOffPeriods,
                            entries: store.entries
                        )
                        await notifications.syncProgressNotifications(
                            entry: store.todayEntry,
                            schedule: store.schedule,
                            timeOffPeriods: store.timeOffPeriods
                        )
                    }
                }
            }
        )
    }

    private func boolBinding(_ keyPath: WritableKeyPath<WorkSchedule, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.schedule[keyPath: keyPath] },
            set: { store.schedule[keyPath: keyPath] = $0 }
        )
    }
}

#Preview("Notifications") {
    NavigationStack {
        NotificationSettingsView(store: .preview())
    }
}
