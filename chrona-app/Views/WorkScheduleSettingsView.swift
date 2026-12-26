import SwiftUI

struct WorkScheduleSettingsView: View {
    let store: TimeTrackerStore

    private let weekdayIDs = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        Form {
            presetsSection
            dailyHoursSection
            workingDaysSection
            dayOverridesSection
        }
        .formStyle(.grouped)
        .appGroupedScrollBackground()
        .navigationTitle("Work Schedule")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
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

    private var dailyHoursSection: some View {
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

            ForEach(store.schedule.scheduleWarnings) { notice in
                CLTNoticeBanner(notice: notice)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .listRowSeparator(.hidden)
            }
        } header: {
            Text("Daily Hours")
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
                                    .fill(active ? Color.appAccentFill : Color.appSubtleFill)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(active ? String(localized: "\(fullLabel) active") : String(localized: "\(fullLabel) inactive"))
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        }
    }

    private var dayOverridesSection: some View {
        Section("Day Overrides") {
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
        }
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

#Preview("Work Schedule") {
    NavigationStack {
        WorkScheduleSettingsView(store: .preview())
    }
}
