import SwiftUI

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case overtime = "Overtime"
    case deficit = "Deficit"
    case alerts = "CLT Alerts"
    case timeOff = "Time Off"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all: String(localized: "All")
        case .overtime: String(localized: "Overtime")
        case .deficit: String(localized: "Deficit")
        case .alerts: String(localized: "CLT Alerts")
        case .timeOff: String(localized: "Time Off")
        }
    }
}

struct HistoryView: View {
    let store: TimeTrackerStore

    @State private var searchText = ""
    @State private var selectedFilter: HistoryFilter = .all
    @State private var showNewEntrySheet = false
    @State private var editingEntry: WorkEntry?

    private var filteredEntries: [(WorkEntry, DailyEvaluation)] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return store.entries.compactMap { entry in
            let eval = store.evaluation(for: entry)

            switch selectedFilter {
            case .all: break
            case .overtime:
                guard eval.balanceMinutes > 0 else { return nil }
            case .deficit:
                guard eval.balanceMinutes < 0 else { return nil }
            case .alerts:
                guard eval.hasWarnings else { return nil }
            case .timeOff:
                guard entry.status != .normal else { return nil }
            }

            if !query.isEmpty {
                let dateStr = entry.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).lowercased()
                let match = dateStr.contains(query)
                    || entry.notes.lowercased().contains(query)
                    || entry.status.title.lowercased().contains(query)
                if !match { return nil }
            }

            return (entry, eval)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                    .padding(.vertical, 8)
                    .background(Color.appCanvasBackground)

                let items = filteredEntries

                if items.isEmpty {
                    ContentUnavailableView {
                        Label("No Matching Records", systemImage: "clock.badge.questionmark")
                    } description: {
                        Text("Try another filter or log a workday below.")
                    } actions: {
                        Button {
                            showNewEntrySheet = true
                        } label: {
                            Label("Log Workday", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.appAccent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.appCanvasBackground)
                } else {
                    List {
                        ForEach(items, id: \.0.id) { entry, eval in
                            Button {
                                editingEntry = entry
                            } label: {
                                HistoryRowView(entry: entry, eval: eval)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.deleteEntry(dateKey: entry.dateKey)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .listRowBackground(Color.appCardBackground)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    #if os(iOS)
                    .listStyle(.insetGrouped)
                    #else
                    .listStyle(.inset)
                    #endif
                }
            }
            .background(Color.appCanvasBackground)
            .navigationTitle("History")
            .searchable(text: $searchText, prompt: "Search notes, date, or status")
            .sheet(isPresented: $showNewEntrySheet) {
                EntryEditorSheet(store: store, date: Date(), existingEntry: nil)
            }
            .sheet(item: $editingEntry) { entry in
                EntryEditorSheet(store: store, date: entry.date, existingEntry: entry)
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    showNewEntrySheet = true
                } label: {
                    Label("Log Day", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(Color.appAccent.opacity(0.14))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.appAccent.opacity(0.25), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                ForEach(HistoryFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.localizedTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.appAccentFill : Color.appCardBackground)
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : Color.appCardBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }
}

private struct HistoryRowView: View {
    let entry: WorkEntry
    let eval: DailyEvaluation

    private var punchSummary: String {
        if entry.status != .normal && entry.punches.isEmpty {
            return entry.status.title
        }
        let sorted = entry.sortedPunches
        guard !sorted.isEmpty else { return String(localized: "No marks recorded") }

        var segments: [String] = []
        var idx = 0
        while idx < sorted.count {
            let start = TimeFormatter.clock(sorted[idx].minutesFromMidnight)
            if idx + 1 < sorted.count {
                let end = TimeFormatter.clock(sorted[idx + 1].minutesFromMidnight)
                segments.append("\(start)–\(end)")
            } else {
                segments.append("\(start)–…")
            }
            idx += 2
        }
        return segments.joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        if entry.status != .normal {
                            Image(systemName: entry.status.symbolName)
                                .font(.caption2)
                                .foregroundStyle(Color.appDeepBlue)
                        }

                        if eval.hasWarnings {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.appWarning)
                        }

                        if entry.punches.count > 4 {
                            Text("\(entry.punches.count) marks")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.appAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.appAccent.opacity(0.14)))
                        }
                    }

                    Text(punchSummary)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(TimeFormatter.duration(eval.workedMinutes))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    BalancePill(
                        minutes: eval.balanceMinutes,
                        toleranceApplied: eval.toleranceApplied,
                        compact: true
                    )
                }
            }

            if !entry.notes.isEmpty {
                Text(entry.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

#Preview("History - Light") {
    HistoryView(store: .preview())
        .preferredColorScheme(.light)
}

#Preview("History - Dark") {
    HistoryView(store: .preview())
        .preferredColorScheme(.dark)
}
