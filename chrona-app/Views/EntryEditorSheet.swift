import SwiftUI

struct EditablePunch: Identifiable, Equatable {
    let id: UUID
    var time: Date
    var nextDay: Bool

    init(id: UUID = UUID(), time: Date, nextDay: Bool = false) {
        self.id = id
        self.time = time
        self.nextDay = nextDay
    }
}

struct EntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: TimeTrackerStore
    let initialDate: Date
    let existingEntry: WorkEntry?

    @State private var selectedDate: Date
    @State private var status: DayStatus
    @State private var punches: [EditablePunch]
    @State private var notes: String
    @State private var showDeleteConfirm = false

    init(store: TimeTrackerStore, date: Date, existingEntry: WorkEntry?) {
        self.store = store
        self.initialDate = date
        self.existingEntry = existingEntry

        let base = existingEntry?.date ?? date
        _selectedDate = State(initialValue: base)
        _status = State(initialValue: existingEntry?.status ?? .normal)

        let existingPunches = (existingEntry?.sortedPunches ?? []).map { record in
            let isNextDay = record.minutesFromMidnight >= 1440
            let normalized = record.minutesFromMidnight % 1440
            return EditablePunch(
                id: record.id,
                time: TimeFormatter.date(fromMinutes: normalized, on: base),
                nextDay: isNextDay
            )
        }
        _punches = State(initialValue: existingPunches)
        _notes = State(initialValue: existingEntry?.notes ?? "")
    }

    private var draftEntry: WorkEntry {
        let converted = punches.map { item -> PunchRecord in
            let mins = TimeFormatter.minutes(from: item.time) + (item.nextDay ? 1440 : 0)
            return PunchRecord(id: item.id, minutesFromMidnight: mins)
        }
        .sorted { $0.minutesFromMidnight < $1.minutesFromMidnight }

        return WorkEntry(
            id: existingEntry?.id ?? UUID(),
            dateKey: DateKey.string(from: selectedDate),
            status: status,
            punches: converted,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var previewEvaluation: DailyEvaluation {
        store.evaluation(for: draftEntry)
    }

    /// Chronologically sorted indices so display labels match actual In/Out order even while editing times.
    private var orderedPunchIndices: [Int] {
        punches.indices.sorted { lhs, rhs in
            let lm = TimeFormatter.minutes(from: punches[lhs].time) + (punches[lhs].nextDay ? 1440 : 0)
            let rm = TimeFormatter.minutes(from: punches[rhs].time) + (punches[rhs].nextDay ? 1440 : 0)
            if lm != rm { return lm < rm }
            return punches[lhs].id.uuidString < punches[rhs].id.uuidString
        }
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

                if status == .normal || !punches.isEmpty {
                    Section {
                        let ordered = orderedPunchIndices
                        let count = ordered.count

                        if count == 0 {
                            Text("No time marks yet. Tap Add Time Mark below or fill from your schedule.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(ordered.enumerated()), id: \.element) { position, arrayIndex in
                                let slot = PunchSlotInfo.describe(
                                    index: position,
                                    totalCount: count,
                                    isDayComplete: count >= 2 && count % 2 == 0
                                )
                                punchRow(slot: slot, punch: $punches[arrayIndex])
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            removePunch(id: punches[arrayIndex].id)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        }

                        Button {
                            addPunch()
                        } label: {
                            let next = PunchSlotInfo.nextAction(afterCount: punches.count)
                            Label("Add Time Mark (\(next.title))", systemImage: "plus.circle.fill")
                        }

                        Button {
                            addPunchPair()
                        } label: {
                            Label("Add In / Out Pair (+2 Marks)", systemImage: "rectangle.stack.badge.plus")
                        }

                        Button {
                            fillFromSchedule()
                        } label: {
                            Label("Fill with Scheduled Times", systemImage: "wand.and.stars")
                        }
                    } header: {
                        HStack {
                            Text("Time Marks (Ponto)")
                            Spacer()
                            if !punches.isEmpty {
                                Text("\(punches.count) \(punches.count == 1 ? "mark" : "marks")")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.appAccent)
                            }
                        }
                    } footer: {
                        Text("Supports 2, 4, 6, 8, or more marks. Marks alternate chronologically between In (Entrada) and Out (Saída). Swipe any mark to remove it.")
                    }
                }

                Section("CLT Preview") {
                    let eval = previewEvaluation
                    LabeledContent("Worked", value: TimeFormatter.duration(eval.workedMinutes))
                        .monospacedDigit()
                    LabeledContent("Breaks (\(eval.breakCount))", value: TimeFormatter.duration(eval.breakMinutes))
                        .monospacedDigit()
                    if eval.breakCount > 1 {
                        LabeledContent("Longest Break", value: TimeFormatter.duration(eval.longestBreakMinutes))
                            .monospacedDigit()
                    }
                    LabeledContent("Expected", value: TimeFormatter.duration(eval.expectedMinutes))
                        .monospacedDigit()
                    LabeledContent("Balance Impact") {
                        BalancePill(
                            minutes: eval.balanceMinutes,
                            toleranceApplied: eval.toleranceApplied,
                            compact: true
                        )
                    }

                    if eval.usedPreAssignedBreak {
                        LabeledContent("Pre-Assigned Break", value: "Art. 74 § 2º CLT")
                            .font(.caption)
                    }
                    if eval.suppressedBreakMinutes > 0 {
                        LabeledContent("Suppressed Break (Art. 71 § 4º)") {
                            Text("\(TimeFormatter.duration(eval.suppressedBreakMinutes)) (+50%)")
                                .monospacedDigit()
                                .foregroundStyle(Color.appWarning)
                        }
                    }
                    if eval.interjornadaDeficitMinutes > 0 {
                        LabeledContent("Interjornada Deficit (Art. 66)") {
                            Text("\(TimeFormatter.duration(eval.interjornadaDeficitMinutes)) (+50%)")
                                .monospacedDigit()
                                .foregroundStyle(Color.appNegative)
                        }
                    }
                    if eval.nightClockMinutes > 0 {
                        LabeledContent("Night Bonus (Art. 73)") {
                            Text("+\(TimeFormatter.duration(eval.nightReducedBonusMinutes))")
                                .monospacedDigit()
                                .foregroundStyle(Color.appDeepBlue)
                        }
                    }

                    ForEach(eval.notices) { notice in
                        CLTNoticeBanner(notice: notice)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowSeparator(.hidden)
                    }
                }

                Section("Notes") {
                    TextField("Optional note (e.g., Sprint review, coffee break)", text: $notes, axis: .vertical)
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
        .frame(minWidth: 500, minHeight: 580)
        #endif
    }

    @ViewBuilder
    private func punchRow(slot: PunchSlotInfo, punch: Binding<EditablePunch>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: slot.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(slot.isClockIn ? Color.appAccent : .orange)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title)
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 6) {
                    Text(slot.portugueseHint)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if punch.wrappedValue.nextDay {
                        Text("+1d")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.appDeepBlue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.appDeepBlue.opacity(0.14)))
                    }
                }
            }

            Spacer(minLength: 6)

            DatePicker("", selection: punch.time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .frame(maxWidth: 102)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    punch.nextDay.wrappedValue.toggle()
                }
            } label: {
                Image(systemName: punch.wrappedValue.nextDay ? "moon.fill" : "moon")
                    .font(.caption)
                    .foregroundStyle(punch.wrappedValue.nextDay ? Color.appDeepBlue : .secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Toggle next-day (+24h) for overnight shifts")

            #if os(macOS)
            Button(role: .destructive) {
                removePunch(id: punch.wrappedValue.id)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.red.opacity(0.85))
            }
            .buttonStyle(.borderless)
            .help("Remove this time mark")
            #endif
        }
    }

    private func addPunch() {
        let suggestedMinutes: Int
        if let last = draftEntry.sortedPunches.last {
            suggestedMinutes = min(last.minutesFromMidnight + 60, 1439 + 300)
        } else {
            suggestedMinutes = store.schedule.window(for: selectedDate)?.startMinutes ?? TimeFormatter.minutes(from: Date())
        }
        let isNextDay = suggestedMinutes >= 1440
        let normalized = suggestedMinutes % 1440
        withAnimation(.snappy(duration: 0.2)) {
            punches.append(
                EditablePunch(
                    time: TimeFormatter.date(fromMinutes: normalized, on: selectedDate),
                    nextDay: isNextDay
                )
            )
        }
    }

    private func addPunchPair() {
        let baseMinutes: Int
        if let last = draftEntry.sortedPunches.last {
            baseMinutes = last.minutesFromMidnight + 15
        } else {
            baseMinutes = store.schedule.window(for: selectedDate)?.startMinutes ?? 9 * 60
        }
        let endMinutes = baseMinutes + 60
        withAnimation(.snappy(duration: 0.2)) {
            punches.append(
                EditablePunch(
                    time: TimeFormatter.date(fromMinutes: baseMinutes % 1440, on: selectedDate),
                    nextDay: baseMinutes >= 1440
                )
            )
            punches.append(
                EditablePunch(
                    time: TimeFormatter.date(fromMinutes: endMinutes % 1440, on: selectedDate),
                    nextDay: endMinutes >= 1440
                )
            )
        }
    }

    private func removePunch(id: UUID) {
        withAnimation(.snappy(duration: 0.2)) {
            punches.removeAll { $0.id == id }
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
        var items: [EditablePunch] = [
            EditablePunch(time: TimeFormatter.date(fromMinutes: window.startMinutes, on: selectedDate))
        ]
        if let bs = window.breakStartMinutes, let be = window.breakEndMinutes {
            items.append(EditablePunch(time: TimeFormatter.date(fromMinutes: bs, on: selectedDate)))
            items.append(EditablePunch(time: TimeFormatter.date(fromMinutes: be, on: selectedDate)))
        }
        items.append(EditablePunch(time: TimeFormatter.date(fromMinutes: window.endMinutes, on: selectedDate)))
        withAnimation(.snappy(duration: 0.2)) {
            punches = items
        }
    }
}
