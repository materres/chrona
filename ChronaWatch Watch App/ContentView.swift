import SwiftUI

struct ContentView: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    let store: WatchStore
    @State private var clockInTrigger = 0
    @State private var clockOutTrigger = 0
    @State private var undoTrigger = 0
    @State private var showUndoConfirm = false

    var body: some View {
        NavigationStack {
            TabView {
                quickPunchPage
                marksListPage
                    .navigationTitle("Marks")
            }
            .tabViewStyle(.verticalPage)
        }
        .sensoryFeedback(.start, trigger: clockInTrigger)
        .sensoryFeedback(.stop, trigger: clockOutTrigger)
        .sensoryFeedback(.warning, trigger: undoTrigger)
    }

    private var balanceTint: Color {
        if store.totalBalanceMinutes == 0 { return .secondary }
        return store.totalBalanceMinutes > 0 ? .appPositive : .appNegative
    }

    private var quickPunchPage: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let worked = store.workedMinutes(at: context.date)
            let progress = store.progress(at: context.date)
            let expectedOut = store.expectedClockOutMinutes(at: context.date)
            let remaining = store.remainingMinutes(at: context.date)
            let next = store.nextAction
            let status = statusBadge

            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(
                            status.color.opacity(isLuminanceReduced ? 0.14 : 0.22),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                        )

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            AngularGradient(
                                colors: progress >= 1
                                    ? [.appSecondaryAccent, .appPositive]
                                    : (store.isClockedIn
                                        ? [.appAccent, .appSecondaryAccent]
                                        : [status.color.opacity(0.8), status.color]),
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(360 * max(progress, 0.01))
                            ),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.snappy(duration: 0.4), value: progress)

                    VStack(spacing: 1) {
                        Text(TimeFormatter.compactClockDuration(worked))
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)

                        Text(ringSublabel(expectedOut: expectedOut, remaining: remaining))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(minWidth: 74, idealWidth: 88, maxWidth: 102, minHeight: 74, idealHeight: 88, maxHeight: 102)
                .opacity(isLuminanceReduced ? 0.75 : 1.0)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(ringAccessibilityLabel(status: status.label, worked: worked, progress: progress, expectedOut: expectedOut, remaining: remaining))

                Button {
                    let isStarting = next.isClockIn
                    withAnimation(.snappy(duration: 0.25)) {
                        store.quickPunchNow()
                    }
                    if isStarting {
                        clockInTrigger += 1
                    } else {
                        clockOutTrigger += 1
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: next.symbolName)
                            .font(.subheadline.weight(.semibold))
                        Text(next.compactTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.glassProminent)
                .tint(buttonTint(for: next))
                .opacity(isLuminanceReduced ? 0.65 : 1.0)

                footerStatusView
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(status.color)
                            .frame(width: 6, height: 6)
                        Text(status.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(status.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .containerBackground(
                status.color.opacity(isLuminanceReduced ? 0.06 : 0.18).gradient,
                for: .tabView
            )
            .onChange(of: context.date) { _, _ in
                store.periodicForegroundTick()
            }
        }
    }

    @ViewBuilder
    private var footerStatusView: some View {
        if isLuminanceReduced {
            Text(TimeFormatter.signedDuration(store.totalBalanceMinutes))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(balanceTint)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        } else if let msg = store.lastStatusMessage {
            Text(msg)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        } else if store.isSyncing && store.lastSyncedAt == nil {
            Text("Syncing…")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        } else if !store.isReachable && store.pendingSyncCount > 0 {
            Text("Offline • \(store.pendingSyncCount) queued")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        } else {
            HStack(spacing: 4) {
                Text(store.isReachable ? "iPhone connected" : "Offline ready")
                    .foregroundStyle(.secondary)
                Text(verbatim: "•")
                    .foregroundStyle(.tertiary)
                Text(TimeFormatter.signedDuration(store.totalBalanceMinutes))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(balanceTint)
            }
            .font(.caption2)
            .minimumScaleFactor(0.75)
            .lineLimit(1)
        }
    }

    private var marksListPage: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let expectedOut = store.expectedClockOutMinutes(at: context.date)

            List {
                Section {
                    HStack {
                        Text("Hours Bank")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(TimeFormatter.signedDuration(store.totalBalanceMinutes))
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(balanceTint)
                    }
                    HStack {
                        Text("Schedule")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(store.scheduleLabel)
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                    }
                    if let expectedOut {
                        HStack {
                            Text("Expected Out")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("~\(TimeFormatter.clock(expectedOut))")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.appAccent)
                        }
                    }
                }

                Section("Today (\(store.todayPunches.count))") {
                    if store.todayPunches.isEmpty {
                        Text("No marks yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        let count = store.todayPunches.count
                        let isDayComplete = count >= 2 && count % 2 == 0
                        ForEach(Array(store.todayPunches.enumerated()), id: \.offset) { index, minutes in
                            let slot = PunchSlotInfo.describe(
                                index: index,
                                totalCount: count,
                                isDayComplete: isDayComplete
                            )
                            HStack(spacing: 8) {
                                Image(systemName: slot.symbolName)
                                    .font(.caption)
                                    .foregroundStyle(
                                        slot.isClockIn
                                            ? (index == 0 ? Color.appAccent : Color.appSecondaryAccent)
                                            : Color.appWarning
                                    )
                                    .frame(width: 18)
                                Text(slot.title)
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Text(TimeFormatter.clock(minutes))
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                            }
                        }
                    }
                }

                Section {
                    if !store.todayPunches.isEmpty {
                        Button(role: .destructive) {
                            showUndoConfirm = true
                        } label: {
                            Label("Undo Last", systemImage: "arrow.uturn.backward")
                        }
                    }

                    Button {
                        store.requestSync()
                    } label: {
                        Label(
                            store.isSyncing
                                ? String(localized: "Syncing…")
                                : (store.pendingSyncCount > 0 ? String(localized: "Sync (\(store.pendingSyncCount) queued)") : String(localized: "Sync iPhone")),
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                    }
                    .disabled(store.isSyncing)
                }
            }
            .confirmationDialog(
                store.todayPunches.last.map { String(localized: "Remove last time mark (\(TimeFormatter.clock($0)))?") }
                    ?? String(localized: "Remove last time mark?"),
                isPresented: $showUndoConfirm,
                titleVisibility: .visible
            ) {
                Button("Undo Last", role: .destructive) {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.undoLastMark()
                    }
                    undoTrigger += 1
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func ringSublabel(expectedOut: Int?, remaining: Int) -> String {
        if store.isClockedIn, let expectedOut {
            return remaining > 0
                ? String(localized: "Out ~\(TimeFormatter.clock(expectedOut))")
                : String(localized: "Goal met")
        }
        if !store.todayPunches.isEmpty {
            return String(localized: "\(store.todayPunches.count) marks")
        }
        if store.expectedMinutes > 0 {
            return String(localized: "Goal: \(TimeFormatter.duration(store.expectedMinutes))")
        }
        return String(localized: "Day off")
    }

    private func ringAccessibilityLabel(
        status: String,
        worked: Int,
        progress: Double,
        expectedOut: Int?,
        remaining: Int
    ) -> String {
        let percent = Int((min(max(progress, 0), 9.99) * 100).rounded())
        var parts = [
            status,
            String(localized: "\(TimeFormatter.duration(worked)) worked"),
            "\(percent)%"
        ]
        if store.isClockedIn, let expectedOut {
            if remaining > 0 {
                parts.append(String(localized: "Expected out \(TimeFormatter.clock(expectedOut))"))
            } else {
                parts.append(String(localized: "Goal met"))
            }
        }
        return parts.joined(separator: ", ")
    }

    private var statusBadge: (label: String, color: Color) {
        if store.isClockedIn {
            return (String(localized: "Working"), .appSecondaryAccent)
        }
        if store.isPaused {
            return (String(localized: "Paused"), .appWarning)
        }
        if store.todayPunches.isEmpty && !store.dayStatusLabel.isEmpty {
            return (store.dayStatusLabel, .appDeepBlue)
        }
        return (String(localized: "Ready"), .secondary)
    }

    private func buttonTint(for slot: PunchSlotInfo) -> Color {
        if slot.isClockIn {
            return slot.index == 0 ? .appAccentFill : .appSecondaryAccentFill
        } else {
            return slot.index == 1 ? .appWarningFill : .appDeepBlueFill
        }
    }
}

#Preview("Watch - Active") {
    ContentView(store: .preview())
}

#Preview("Watch - Empty") {
    ContentView(store: WatchStore())
}
