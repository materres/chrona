import SwiftUI

struct TimeOffCalendarView: View {
    let store: TimeTrackerStore
    @Binding var appearanceMode: AppearanceMode

    @State private var displayedMonth: Date = Calendar.current.startOfDay(for: Date())
    @State private var sheetRequest: TimeOffSheetRequest?

    private let calendar = Calendar.current

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...]) + Array(symbols[..<first])
    }

    private var todayKey: String {
        DateKey.string(from: Date(), calendar: calendar)
    }

    private var activeAndUpcomingPeriods: [TimeOffPeriod] {
        store.timeOffPeriods
            .filter { $0.endDateKey >= todayKey }
            .sorted { $0.startDateKey < $1.startDateKey }
    }

    private var pastPeriods: [TimeOffPeriod] {
        store.timeOffPeriods
            .filter { $0.endDateKey < todayKey }
            .sorted { $0.startDateKey > $1.startDateKey }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    calendarCard

                    Button {
                        sheetRequest = TimeOffSheetRequest(
                            existingPeriod: nil,
                            initialDate: Date()
                        )
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.body.weight(.semibold))
                            Text("Add Vacation or Shutdown")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.appAccent)

                    if store.timeOffPeriods.isEmpty {
                        emptyPeriodsCard
                    } else {
                        if !activeAndUpcomingPeriods.isEmpty {
                            periodSection(title: "Active & Upcoming", periods: activeAndUpcomingPeriods)
                        }
                        if !pastPeriods.isEmpty {
                            periodSection(title: "Past Periods", periods: pastPeriods)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .background(Color.appCanvasBackground)
            .navigationTitle("Calendar")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        sheetRequest = TimeOffSheetRequest(existingPeriod: nil, initialDate: Date())
                    } label: {
                        Label("Add Period", systemImage: "plus")
                    }
                    .help("Add a vacation or shutdown period")
                }

                #if os(iOS)
                ToolbarSpacer(.fixed, placement: .primaryAction)
                #endif

                ToolbarItem(placement: .primaryAction) {
                    ThemeSwitcherButton(appearanceMode: $appearanceMode)
                }
            }
            .sheet(item: $sheetRequest) { request in
                TimeOffPeriodSheet(
                    store: store,
                    existingPeriod: request.existingPeriod,
                    initialDate: request.initialDate
                )
            }
        }
    }

    private var calendarCard: some View {
        let cells = monthDayCells(for: displayedMonth)

        return VStack(spacing: 16) {
            HStack {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.appSubtleFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous month")

                Spacer()

                Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)

                Spacer()

                Button("Today") {
                    withAnimation(.snappy(duration: 0.2)) {
                        displayedMonth = Date()
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.appAccent.opacity(0.12)))
                .buttonStyle(.plain)

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.appSubtleFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next month")
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 2)
                }

                ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                    if let date {
                        dayCell(for: date)
                    } else {
                        Color.clear
                            .frame(height: 40)
                    }
                }
            }

            Divider()

            HStack(spacing: 14) {
                legendItem(color: .appSecondaryAccent, label: "Vacation")
                legendItem(color: .appDeepBlue, label: "Shutdown")
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "bell.slash.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Alerts silenced")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .appCard(cornerRadius: 22, padding: 16)
    }

    private func dayCell(for date: Date) -> some View {
        let key = DateKey.string(from: date, calendar: calendar)
        let isToday = key == todayKey
        let period = store.timeOffPeriod(on: key)
        let entry = store.entry(for: key)
        let dayNumber = calendar.component(.day, from: date)

        let effectiveKind: TimeOffKind? = {
            if let period { return period.kind }
            if entry?.status == .vacation { return .vacation }
            if entry?.status == .shutdown { return .shutdown }
            return nil
        }()

        let fillColor: Color = {
            switch effectiveKind {
            case .vacation: Color.appSecondaryAccent.opacity(0.22)
            case .shutdown: Color.appDeepBlue.opacity(0.22)
            case nil: Color.clear
            }
        }()

        let textColor: Color = {
            switch effectiveKind {
            case .vacation: .appSecondaryAccent
            case .shutdown: .appDeepBlue
            case nil: isToday ? .appAccent : .primary
            }
        }()

        return Button {
            if let period {
                sheetRequest = TimeOffSheetRequest(existingPeriod: period, initialDate: date)
            } else {
                sheetRequest = TimeOffSheetRequest(existingPeriod: nil, initialDate: date)
            }
        } label: {
            VStack(spacing: 2) {
                Text("\(dayNumber)")
                    .font(.subheadline.weight(isToday || effectiveKind != nil ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(textColor)

                if let effectiveKind {
                    Circle()
                        .fill(effectiveKind == .vacation ? Color.appSecondaryAccent : Color.appDeepBlue)
                        .frame(width: 5, height: 5)
                } else {
                    Color.clear.frame(width: 5, height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isToday ? Color.appAccent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(for: date, kind: effectiveKind, isToday: isToday))
    }

    private func periodSection(title: String, periods: [TimeOffPeriod]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 4)

            ForEach(periods) { period in
                periodRow(period)
            }
        }
    }

    private func periodRow(_ period: TimeOffPeriod) -> some View {
        let tint: Color = period.kind == .vacation ? .appSecondaryAccent : .appDeepBlue
        let isActive = period.contains(dateKey: todayKey)
        let days = period.dayCount(calendar: calendar)
        let workingDays = period.workingDayCount(schedule: store.schedule, calendar: calendar)

        return Button {
            sheetRequest = TimeOffSheetRequest(existingPeriod: period, initialDate: period.startDate)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: period.kind.symbolName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(period.kind.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        if isActive {
                            Text("Active")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(tint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(tint.opacity(0.14)))
                        }

                        Image(systemName: "bell.slash.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Text("\(period.formattedRange(calendar: calendar)) • \(days)d (\(workingDays) work)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    if !period.notes.isEmpty {
                        Text(period.notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button(role: .destructive) {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.deleteTimeOffPeriod(id: period.id)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(period.kind.title) period")
            }
            .appCard(cornerRadius: 18, padding: 14)
        }
        .buttonStyle(.plain)
    }

    private var emptyPeriodsCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 32))
                .foregroundStyle(Color.appAccent)
            Text("No Vacation or Shutdown Periods")
                .font(.subheadline.weight(.semibold))
            Text("Tap any day on the calendar or use the button above to add a period. Schedule and goal notifications are automatically silenced on those days.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .appCard(cornerRadius: 20, padding: 20)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color.opacity(0.35))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(color, lineWidth: 1)
                )
                .frame(width: 12, height: 12)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

    private func shiftMonth(by delta: Int) {
        if let updated = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            withAnimation(.snappy(duration: 0.2)) {
                displayedMonth = updated
            }
        }
    }

    private func monthDayCells(for month: Date) -> [Date?] {
        let components = calendar.dateComponents([.year, .month], from: month)
        guard let startOfMonth = calendar.date(from: components),
              let range = calendar.range(of: .day, in: .month, for: startOfMonth) else {
            return []
        }

        let firstWeekday = calendar.component(.weekday, from: startOfMonth)
        let leadingEmpty = (firstWeekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leadingEmpty)

        for day in range {
            if let date = calendar.date(byAdding: .day, value: day - 1, to: startOfMonth) {
                cells.append(date)
            }
        }
        return cells
    }

    private func accessibilityLabel(for date: Date, kind: TimeOffKind?, isToday: Bool) -> String {
        var parts = [date.formatted(.dateTime.weekday(.wide).month(.wide).day())]
        if isToday { parts.append("today") }
        if let kind { parts.append("\(kind.title), notifications silenced") }
        return parts.joined(separator: ", ")
    }
}

private struct TimeOffSheetRequest: Identifiable {
    let id = UUID()
    let existingPeriod: TimeOffPeriod?
    let initialDate: Date
}

struct TimeOffPeriodSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: TimeTrackerStore
    let existingPeriod: TimeOffPeriod?

    @State private var kind: TimeOffKind
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var notes: String
    @State private var showDeleteConfirm = false

    private let quickDurations = [1, 5, 10, 15, 30]

    init(store: TimeTrackerStore, existingPeriod: TimeOffPeriod?, initialDate: Date) {
        self.store = store
        self.existingPeriod = existingPeriod
        _kind = State(initialValue: existingPeriod?.kind ?? .vacation)
        _startDate = State(initialValue: existingPeriod?.startDate ?? initialDate)
        _endDate = State(initialValue: existingPeriod?.endDate ?? initialDate)
        _notes = State(initialValue: existingPeriod?.notes ?? "")
    }

    private var draftPeriod: TimeOffPeriod {
        TimeOffPeriod(
            id: existingPeriod?.id ?? UUID(),
            kind: kind,
            startDate: startDate,
            endDate: endDate,
            notes: notes
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Type") {
                    Picker("Period Type", selection: $kind) {
                        ForEach(TimeOffKind.allCases) { item in
                            Label("\(item.title) (\(item.portugueseLabel))", systemImage: item.symbolName)
                                .tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Dates") {
                    DatePicker("Start Date", selection: $startDate, displayedComponents: .date)
                        .onChange(of: startDate) { _, newStart in
                            if endDate < newStart {
                                endDate = newStart
                            }
                        }

                    DatePicker("End Date", selection: $endDate, in: startDate..., displayedComponents: .date)

                    HStack(spacing: 8) {
                        ForEach(quickDurations, id: \.self) { days in
                            let currentDays = draftPeriod.dayCount()
                            Button {
                                if let target = Calendar.current.date(byAdding: .day, value: days - 1, to: startDate) {
                                    endDate = target
                                }
                            } label: {
                                Text("\(days)d")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(currentDays == days ? Color.white : Color.primary)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(currentDays == days ? Color.appAccent : Color.appSubtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Impact") {
                    let draft = draftPeriod
                    let totalDays = draft.dayCount()
                    let workDays = draft.workingDayCount(schedule: store.schedule)

                    HStack(spacing: 10) {
                        Image(systemName: "bell.slash.fill")
                            .foregroundStyle(kind == .vacation ? Color.appSecondaryAccent : Color.appDeepBlue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(totalDays) calendar \(totalDays == 1 ? "day" : "days") • \(workDays) working \(workDays == 1 ? "day" : "days")")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Text("All schedule and progress notifications are silenced during this period.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section("Notes") {
                    TextField("Optional note (e.g., Year-end collective recess)", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if existingPeriod != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete Period", systemImage: "trash")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(existingPeriod == nil ? "Add Period" : "Edit Period")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.upsertTimeOffPeriod(draftPeriod)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Delete this \(kind.title.lowercased()) period?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Period", role: .destructive) {
                    if let existingPeriod {
                        store.deleteTimeOffPeriod(id: existingPeriod.id)
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
        #endif
    }
}

#Preview("Calendar - Light") {
    TimeOffCalendarView(store: .preview(), appearanceMode: .constant(.light))
        .preferredColorScheme(.light)
}

#Preview("Calendar - Dark") {
    TimeOffCalendarView(store: .preview(), appearanceMode: .constant(.dark))
        .preferredColorScheme(.dark)
}
