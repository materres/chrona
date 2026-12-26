import SwiftUI
import UserNotifications
#if os(iOS)
import UIKit
#endif

struct ScheduleSettingsView: View {
    let store: TimeTrackerStore
    @Binding var appearanceMode: AppearanceMode

    @State private var notifications = NotificationManager.shared

    private var activeLanguageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale.current.localizedString(forIdentifier: code)?.localizedCapitalized ?? String(localized: "System")
    }

    private var activeCLTRulesCount: Int {
        [
            store.schedule.useCLTTolerance,
            store.schedule.trackNightShift,
            store.schedule.allowCollectiveReducedBreak,
            store.schedule.allowSplitBreak,
            store.schedule.allowExtendedBreakOver2h,
            store.schedule.usePreAssignedBreak
        ].filter { $0 }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                scheduleSection
                notificationsSection
                appearanceSection
                dataSection
            }
            .formStyle(.grouped)
            .appGroupedScrollBackground()
            .navigationTitle("Settings")
        }
    }

    private var scheduleSection: some View {
        Section("Schedule & Compliance") {
            NavigationLink {
                WorkScheduleSettingsView(store: store)
            } label: {
                LabeledContent {
                    HStack(spacing: 6) {
                        if !store.schedule.scheduleWarnings.isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(Color.appWarning)
                        }
                        Text("\(TimeFormatter.clock(store.schedule.startMinutes))–\(TimeFormatter.clock(store.schedule.endMinutes)) • \(TimeFormatter.duration(store.schedule.weeklyMinutes))")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Work Schedule", systemImage: "calendar.badge.clock")
                }
            }

            NavigationLink {
                CLTRulesSettingsView(store: store)
            } label: {
                LabeledContent {
                    Text("\(activeCLTRulesCount) active")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } label: {
                    Label("CLT Rules & Agreements", systemImage: "checkmark.shield")
                }
            }
        }
    }

    private var notificationsSection: some View {
        Section("Notifications") {
            NavigationLink {
                NotificationSettingsView(store: store)
            } label: {
                LabeledContent {
                    if !store.schedule.notificationsEnabled {
                        Text("Off")
                            .foregroundStyle(.secondary)
                    } else if notifications.authorizationStatus == .denied {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(Color.appWarning)
                            Text("Denied")
                                .foregroundStyle(Color.appWarning)
                        }
                    } else if store.isTodaySilenced {
                        Text("Silenced today")
                            .foregroundStyle(Color.appSecondaryAccent)
                    } else {
                        Text("\(notifications.scheduledCount) scheduled")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Notifications", systemImage: "bell.badge")
                }
            }
        }
    }

    private var appearanceSection: some View {
        Section {
            HStack(spacing: 10) {
                ForEach(AppearanceMode.allCases) { mode in
                    let isSelected = appearanceMode == mode
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            appearanceMode = mode
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: mode.symbolName)
                                .font(.title2)
                                .foregroundStyle(isSelected ? Color.white : Color.appAccent)
                            Text(mode.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                            Text(mode.subtitle)
                                .font(.caption2)
                                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(isSelected ? Color.appAccentFill : Color.appSubtleFill)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

            #if os(iOS)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                LabeledContent {
                    HStack(spacing: 4) {
                        Text(activeLanguageName)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                } label: {
                    Label("App Language", systemImage: "globe")
                }
            }
            .foregroundStyle(.primary)
            #else
            LabeledContent {
                Text(activeLanguageName)
                    .foregroundStyle(.secondary)
            } label: {
                Label("App Language", systemImage: "globe")
            }
            #endif
        } header: {
            Text("Appearance")
        } footer: {
            #if os(iOS)
            Text("Switch between Light, Dark, or System appearance. Journey follows your device language by default; tap App Language to change it in iOS Settings.")
            #else
            Text("Switch between Light, Dark, or System appearance. Journey follows your macOS language (System Settings → General → Language & Region).")
            #endif
        }
    }

    private var dataSection: some View {
        Section("Data & Export") {
            ShareLink(
                item: store.exportCSV(),
                subject: Text("CLT Work Hours Report"),
                message: Text("Exported work hours log and balance.")
            ) {
                Label("Export History as CSV", systemImage: "square.and.arrow.up")
            }

            NavigationLink {
                DataManagementSettingsView(store: store)
            } label: {
                Label("Sample & Reset Data", systemImage: "externaldrive.badge.exclamationmark")
            }
        }
    }
}

#Preview("Settings - Light") {
    ScheduleSettingsView(store: .preview(), appearanceMode: .constant(.light))
        .preferredColorScheme(.light)
}

#Preview("Settings - Dark") {
    ScheduleSettingsView(store: .preview(), appearanceMode: .constant(.dark))
        .preferredColorScheme(.dark)
}
