import SwiftUI
import UserNotifications
#if os(iOS)
import UIKit
#endif

struct ScheduleSettingsView: View {
    let store: TimeTrackerStore
    @Binding var appearanceMode: AppearanceMode

    @State private var showClearConfirm = false
    @State private var showResetSampleConfirm = false
    @State private var testNotificationFeedback: String?
    @State private var notifications = NotificationManager.shared

    private let weekdayIDs = [2, 3, 4, 5, 6, 7, 1]

    private var activeLanguageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale.current.localizedString(forIdentifier: code)?.localizedCapitalized ?? String(localized: "System")
    }

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                notificationsSection
                presetsSection
                scheduleTimesSection
                workingDaysSection
                cltRulesSection
                cltReferenceSection
                dataSection
            }
            .formStyle(.grouped)
            .navigationTitle("Schedule & Settings")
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
                                .fill(isSelected ? Color.appAccent : Color.appSubtleFill)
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

    private var notificationsSection: some View {
        Section {
            Toggle(isOn: notificationsEnabledBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Schedule Notifications")
                    Text("Get alerted with an \"Add Time Mark\" action button.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if store.schedule.notificationsEnabled {
                Toggle("Start Time (\(TimeFormatter.clock(store.schedule.startMinutes)))", isOn: boolBinding(\.notifyOnStart))
                Toggle("Break Start (\(TimeFormatter.clock(store.schedule.breakStartMinutes)))", isOn: boolBinding(\.notifyOnBreakStart))
                Toggle("Break End (\(TimeFormatter.clock(store.schedule.breakEndMinutes)))", isOn: boolBinding(\.notifyOnBreakEnd))
                Toggle("End Work (\(TimeFormatter.clock(store.schedule.endMinutes)))", isOn: boolBinding(\.notifyOnEnd))
                Toggle("Break Time Reached (\(TimeFormatter.duration(store.schedule.breakDurationMinutes)))", isOn: boolBinding(\.notifyOnBreakTimeReached))
                Toggle("Daily Work Goal Reached (\(TimeFormatter.duration(store.schedule.standardDailyMinutes)))", isOn: boolBinding(\.notifyOnWorkedTimeReached))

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
        } header: {
            Text("Notifications")
        } footer: {
            Text("Schedule alerts repeat on your active working days. Goal alerts dynamically trigger once your recorded break or worked time reaches your daily target. Expand or hold any alert to tap \"Add Time Mark\" without opening the app.")
        }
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

    private var presetsSection: some View {
        Section("CLT Quick Presets") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(WorkSchedulePreset.all) { preset in
                    let isCurrent = store.schedule.startMinutes == preset.schedule.startMinutes
                        && store.schedule.breakStartMinutes == preset.schedule.breakStartMinutes
                        && store.schedule.breakEndMinutes == preset.schedule.breakEndMinutes
                        && store.schedule.endMinutes == preset.schedule.endMinutes
                        && store.schedule.workingWeekdays == preset.schedule.workingWeekdays
                        && store.schedule.hasCustomFridayEnd == preset.schedule.hasCustomFridayEnd
                        && store.schedule.hasCustomSaturday == preset.schedule.hasCustomSaturday

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            var updated = preset.schedule
                            updated.useCLTTolerance = store.schedule.useCLTTolerance
                            updated.trackNightShift = store.schedule.trackNightShift
                            updated.allowCollectiveReducedBreak = store.schedule.allowCollectiveReducedBreak
                            updated.allowSplitBreak = store.schedule.allowSplitBreak
                            updated.allowExtendedBreakOver2h = store.schedule.allowExtendedBreakOver2h
                            updated.usePreAssignedBreak = store.schedule.usePreAssignedBreak
                            updated.notificationsEnabled = store.schedule.notificationsEnabled
                            updated.notifyOnStart = store.schedule.notifyOnStart
                            updated.notifyOnBreakStart = store.schedule.notifyOnBreakStart
                            updated.notifyOnBreakEnd = store.schedule.notifyOnBreakEnd
                            updated.notifyOnEnd = store.schedule.notifyOnEnd
                            updated.notifyOnBreakTimeReached = store.schedule.notifyOnBreakTimeReached
                            updated.notifyOnWorkedTimeReached = store.schedule.notifyOnWorkedTimeReached
                            store.schedule = updated
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isCurrent ? Color.appAccent : Color.primary)
                            Text(preset.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isCurrent ? Color.appAccent.opacity(0.14) : Color.appSubtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isCurrent ? Color.appAccent : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        }
    }

    private var scheduleTimesSection: some View {
        Section {
            DatePicker("Start Time", selection: scheduleBinding(\.startMinutes), displayedComponents: .hourAndMinute)
            DatePicker("Break Start", selection: scheduleBinding(\.breakStartMinutes), displayedComponents: .hourAndMinute)
            DatePicker("Break End", selection: scheduleBinding(\.breakEndMinutes), displayedComponents: .hourAndMinute)
            DatePicker("End Time", selection: scheduleBinding(\.endMinutes), displayedComponents: .hourAndMinute)

            LabeledContent("Break Duration", value: TimeFormatter.duration(store.schedule.breakDurationMinutes))
                .monospacedDigit()
            LabeledContent("Daily Net Hours", value: TimeFormatter.duration(store.schedule.standardDailyMinutes))
                .monospacedDigit()
            LabeledContent("Weekly Total", value: TimeFormatter.duration(store.schedule.weeklyMinutes))
                .monospacedDigit()

            Toggle("Custom Friday End Time", isOn: boolBinding(\.hasCustomFridayEnd))
            if store.schedule.hasCustomFridayEnd {
                DatePicker("Friday End Time", selection: scheduleBinding(\.fridayEndMinutes), displayedComponents: .hourAndMinute)
            }

            if store.schedule.workingWeekdays.contains(7) {
                Toggle("Custom Saturday Shift (No Break)", isOn: boolBinding(\.hasCustomSaturday))
                if store.schedule.hasCustomSaturday {
                    DatePicker("Saturday Start", selection: scheduleBinding(\.saturdayStartMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Saturday End", selection: scheduleBinding(\.saturdayEndMinutes), displayedComponents: .hourAndMinute)
                }
            }

            ForEach(store.schedule.scheduleWarnings) { notice in
                CLTNoticeBanner(notice: notice)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .listRowSeparator(.hidden)
            }
        } header: {
            Text("Work Schedule")
        } footer: {
            Text("Changes automatically recalculate your CLT balance across your history.")
        }
    }

    private var workingDaysSection: some View {
        let shortSymbols = Calendar.current.shortStandaloneWeekdaySymbols
        let fullSymbols = Calendar.current.standaloneWeekdaySymbols
        return Section("Working Days") {
            HStack(spacing: 8) {
                ForEach(weekdayIDs, id: \.self) { dayID in
                    let active = store.schedule.workingWeekdays.contains(dayID)
                    let shortLabel = shortSymbols[dayID - 1]
                    let fullLabel = fullSymbols[dayID - 1]
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            var updated = store.schedule.workingWeekdays
                            if active {
                                updated.remove(dayID)
                            } else {
                                updated.insert(dayID)
                            }
                            store.schedule.workingWeekdays = updated
                        }
                    } label: {
                        Text(shortLabel)
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(active ? Color.white : Color.secondary)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(active ? Color.appAccent : Color.appSubtleFill)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(active ? String(localized: "\(fullLabel) active") : String(localized: "\(fullLabel) inactive"))
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        }
    }

    private var cltRulesSection: some View {
        Section {
            Toggle(isOn: boolBinding(\.useCLTTolerance)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CLT Punch Tolerance (Art. 58 § 1º)")
                    Text("Disregard variations up to 5m per punch and 10m total daily.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: boolBinding(\.trackNightShift)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Track Night Shift Bonus (Art. 73)")
                    Text("Flag hours between 22:00–05:00 with reduced hour credit (52m30s) and post-05:00 extension (Súmula 60, II).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: boolBinding(\.allowCollectiveReducedBreak)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ACT/CCT Reduced Break (Art. 611-A, III)")
                    Text("Allow reducing >6h intrajornada break minimum from 1h down to the 30m statutory floor.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: boolBinding(\.allowSplitBreak)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Split Intrajornada Break (STF Tema 1046)")
                    Text("Evaluate total combined pauses across the shift under collective agreement instead of a single continuous break.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: boolBinding(\.allowExtendedBreakOver2h)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Extended Break Over 2h (Art. 71 caput)")
                    Text("Suppress warnings when written or collective agreement permits breaks longer than 2 hours.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: boolBinding(\.usePreAssignedBreak)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pre-Assigned Break (Art. 74 § 2º)")
                    Text("Automatically deduct scheduled break on 2-mark days spanning the break window.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("CLT Calculation Rules")
        }
    }

    private var cltReferenceSection: some View {
        Section("Brazilian CLT Quick Reference") {
            referenceRow(
                article: "Art. 58 § 1º CLT / Súmula 366",
                detail: String(localized: "Standard max: 8h/day, 44h/week. Tolerance: 5m/punch and 10m/day total.")
            )
            referenceRow(
                article: "Art. 59 CLT",
                detail: String(localized: "Overtime capped at 2h/day (+50% min) and 10h daily ceiling. Hours Bank: 6m individual, 12m ACT/CCT.")
            )
            referenceRow(
                article: "Art. 66 CLT / OJ 355 TST",
                detail: String(localized: "Interjornada: min 11h consecutive rest between shifts; suppressed rest owed at +50%.")
            )
            referenceRow(
                article: "Art. 67 CLT / CF Art. 7º XV",
                detail: String(localized: "Mandatory 24h consecutive weekly paid rest (DSR), preferentially on Sundays.")
            )
            referenceRow(
                article: "Art. 70 CLT",
                detail: String(localized: "Sundays and national holidays overtime counts at 100%.")
            )
            referenceRow(
                article: "Art. 71 / § 4º & Art. 611-A, III",
                detail: String(localized: "Intrajornada: ≥1h (>6h), ≥15m (4h–6h), max 2h. Partial suppression indemnifies only missing time at +50% (indemnity, Lei 13.467/2017 & TST Tema 23). ACT/CCT may reduce to 30m or split pauses (STF Tema 1046).")
            )
            referenceRow(
                article: "Art. 73 CLT / Súmula 60, II TST",
                detail: String(localized: "Urban night work (22:00–05:00): 52m30s equals 1 paid hour (+20% min), extending past 05:00 after 4h+ night shift.")
            )
            referenceRow(
                article: "Art. 74 § 2º CLT",
                detail: String(localized: "Allows pre-assigning the break window when employees only punch entry and exit.")
            )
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

            Button {
                showResetSampleConfirm = true
            } label: {
                Label("Load Sample History", systemImage: "arrow.counterclockwise")
            }

            Button(role: .destructive) {
                showClearConfirm = true
            } label: {
                Label("Clear All Entries", systemImage: "trash")
            }
        }
    }

    private func referenceRow(article: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(article)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.appAccent)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func scheduleBinding(_ keyPath: WritableKeyPath<WorkSchedule, Int>) -> Binding<Date> {
        Binding(
            get: { TimeFormatter.date(fromMinutes: store.schedule[keyPath: keyPath]) },
            set: { store.schedule[keyPath: keyPath] = TimeFormatter.minutes(from: $0) }
        )
    }

    private func boolBinding(_ keyPath: WritableKeyPath<WorkSchedule, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.schedule[keyPath: keyPath] },
            set: { store.schedule[keyPath: keyPath] = $0 }
        )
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
