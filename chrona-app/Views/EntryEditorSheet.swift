import SwiftUI

struct EntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: TimeTrackerStore
    let initialDate: Date
    let existingEntry: WorkEntry?

    @State private var selectedDate: Date
    @State private var status: DayStatus
    @State private var hasClockIn: Bool
    @State private var clockInDate: Date
    @State private var hasBreakStart: Bool
    @State private var breakStartDate: Date
    @State private var hasBreakEnd: Bool
    @State private var breakEndDate: Date
    @State private var hasClockOut: Bool
    @State private var clockOutDate: Date
    @State private var notes: String
    @State private var showDeleteConfirm = false

    init(store: TimeTrackerStore, date: Date, existingEntry: WorkEntry?) {
        self.store = store
        self.initialDate = date
        self.existingEntry = existingEntry

        let base = existingEntry?.date ?? date
        let window = store.schedule.window(for: base)

        _selectedDate = State(initialValue: base)
        _status = State(initialValue: existingEntry?.status ?? .normal)

        let inMin = existingEntry?.punch(of: .clockIn)?.minutesFromMidnight ?? window?.startMinutes ?? 9 * 60
        let bsMin = existingEntry?.punch(of: .breakStart)?.minutesFromMidnight ?? window?.breakStartMinutes ?? 12 * 60
        let beMin = existingEntry?.punch(of: .breakEnd)?.minutesFromMidnight ?? window?.breakEndMinutes ?? 13 * 60
        let outMin = existingEntry?.punch(of: .clockOut)?.minutesFromMidnight ?? window?.endMinutes ?? 18 * 60

        _hasClockIn = State(initialValue: existingEntry?.punch(of: .clockIn) != nil)
        _clockInDate = State(initialValue: TimeFormatter.date(fromMinutes: inMin, on: base))

        _hasBreakStart = State(initialValue: existingEntry?.punch(of: .breakStart) != nil)
        _breakStartDate = State(initialValue: TimeFormatter.date(fromMinutes: bsMin, on: base))

        _hasBreakEnd = State(initialValue: existingEntry?.punch(of: .breakEnd) != nil)
        _breakEndDate = State(initialValue: TimeFormatter.date(fromMinutes: beMin, on: base))

        _hasClockOut = State(initialValue: existingEntry?.punch(of: .clockOut) != nil)
        _clockOutDate = State(initialValue: TimeFormatter.date(fromMinutes: outMin, on: base))

        _notes = State(initialValue: existingEntry?.notes ?? "")
    }

    private var draftEntry: WorkEntry {
        var punches: [PunchRecord] = []
        if hasClockIn {
            punches.append(PunchRecord(type: .clockIn, minutesFromMidnight: TimeFormatter.minutes(from: clockInDate)))
        }
        if hasBreakStart {
            punches.append(PunchRecord(type: .breakStart, minutesFromMidnight: TimeFormatter.minutes(from: breakStartDate)))
        }
        if hasBreakEnd {
            let beMin = TimeFormatter.minutes(from: breakEndDate)
            punches.append(PunchRecord(type: .breakEnd, minutesFromMidnight: beMin))
        }
        if hasClockOut {
            var outMin = TimeFormatter.minutes(from: clockOutDate)
            if hasClockIn {
                let inMin = TimeFormatter.minutes(from: clockInDate)
                if outMin < inMin {
                    outMin += 1440
                }
            }
            punches.append(PunchRecord(type: .clockOut, minutesFromMidnight: outMin))
        }

        return WorkEntry(
            id: existingEntry?.id ?? UUID(),
            dateKey: DateKey.string(from: selectedDate),
            status: status,
            punches: punches,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var previewEvaluation: DailyEvaluation {
        store.evaluation(for: draftEntry)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Date & Status") {
                    DatePicker("Day", selection: $selectedDate, displayedComponents: .date)
                        .disabled(existingEntry != nil)

                    Picker("Status", selection: $status) {
                        ForEach(DayStatus.allCases) { item in
                            Label("\(item.title) (\(item.portugueseLabel))", systemImage: item.symbolName)
                                .tag(item)
                        }
                    }
                }

                if status == .normal || hasClockIn || hasClockOut {
                    Section {
                        punchRow(
                            type: .clockIn,
                            isEnabled: $hasClockIn,
                            time: $clockInDate
                        )
                        punchRow(
                            type: .breakStart,
                            isEnabled: $hasBreakStart,
                            time: $breakStartDate
                        )
                        punchRow(
                            type: .breakEnd,
                            isEnabled: $hasBreakEnd,
                            time: $breakEndDate
                        )
                        punchRow(
                            type: .clockOut,
                            isEnabled: $hasClockOut,
                            time: $clockOutDate
                        )

                        Button {
                            fillFromSchedule()
                        } label: {
                            Label("Fill with Scheduled Times", systemImage: "wand.and.stars")
                        }
                    } header: {
                        Text("Time Punches (Ponto)")
                    } footer: {
                        Text("Toggle each punch to include or leave blank. Overnight clock-outs earlier than clock-in are counted past midnight.")
                    }
                }

                Section("CLT Preview") {
                    let eval = previewEvaluation
                    LabeledContent("Worked", value: TimeFormatter.duration(eval.workedMinutes))
                        .monospacedDigit()
                    LabeledContent("Break", value: TimeFormatter.duration(eval.breakMinutes))
                        .monospacedDigit()
                    LabeledContent("Expected", value: TimeFormatter.duration(eval.expectedMinutes))
                        .monospacedDigit()
                    LabeledContent("Balance Impact") {
                        BalancePill(
                            minutes: eval.balanceMinutes,
                            toleranceApplied: eval.toleranceApplied,
                            compact: true
                        )
                    }

                    if eval.nightClockMinutes > 0 {
                        LabeledContent("Night Bonus (Art. 73)") {
                            Text("+\(TimeFormatter.duration(eval.nightReducedBonusMinutes))")
                                .monospacedDigit()
                                .foregroundStyle(.indigo)
                        }
                    }

                    ForEach(eval.notices) { notice in
                        CLTNoticeBanner(notice: notice)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowSeparator(.hidden)
                    }
                }

                Section("Notes") {
                    TextField("Optional note (e.g., Sprint review, medical cert.)", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if existingEntry != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete Day Record", systemImage: "trash")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(existingEntry == nil ? "Log Workday" : "Edit Workday")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.upsert(draftEntry)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Delete this day's record?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Record", role: .destructive) {
                    if let existingEntry {
                        store.deleteEntry(dateKey: existingEntry.dateKey)
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    @ViewBuilder
    private func punchRow(type: PunchType, isEnabled: Binding<Bool>, time: Binding<Date>) -> some View {
        HStack {
            Toggle(isOn: isEnabled.animation(.snappy(duration: 0.2))) {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(type.title)
                        Text(type.portugueseHint)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: type.symbolName)
                        .foregroundStyle(isEnabled.wrappedValue ? Color.appAccent : .secondary)
                }
            }
            .toggleStyle(.checkboxOrSwitch)

            if isEnabled.wrappedValue {
                DatePicker("", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .frame(maxWidth: 110)
            }
        }
    }

    private func fillFromSchedule() {
        let window = store.schedule.window(for: selectedDate) ?? DayScheduleWindow(
            startMinutes: store.schedule.startMinutes,
            breakStartMinutes: store.schedule.breakStartMinutes,
            breakEndMinutes: store.schedule.breakEndMinutes,
            endMinutes: store.schedule.endMinutes
        )

        status = .normal
        hasClockIn = true
        clockInDate = TimeFormatter.date(fromMinutes: window.startMinutes, on: selectedDate)

        if let bs = window.breakStartMinutes, let be = window.breakEndMinutes {
            hasBreakStart = true
            breakStartDate = TimeFormatter.date(fromMinutes: bs, on: selectedDate)
            hasBreakEnd = true
            breakEndDate = TimeFormatter.date(fromMinutes: be, on: selectedDate)
        } else {
            hasBreakStart = false
            hasBreakEnd = false
        }

        hasClockOut = true
        clockOutDate = TimeFormatter.date(fromMinutes: window.endMinutes, on: selectedDate)
    }
}

private extension ToggleStyle where Self == SwitchToggleStyle {
    static var checkboxOrSwitch: SwitchToggleStyle { .switch }
}
