import SwiftUI

private enum WatchPalette {
    /// Luminous Cerulean matching Icon 6 (`#4EB4F0` for dark watchOS displays).
    static let cerulean = Color(red: 0.306, green: 0.706, blue: 0.941)
    /// Luminous Aqua-Teal matching Icon 6 (`#6EE0E3` for dark watchOS displays).
    static let aquaTeal = Color(red: 0.431, green: 0.878, blue: 0.890)
    /// Deep Slate Blue complementing the dial for final clock-out.
    static let deepBlue = Color(red: 0.478, green: 0.659, blue: 0.890)
    /// Fresh sea-emerald for positive balance / completed goal.
    static let positive = Color(red: 0.235, green: 0.839, blue: 0.686)
    /// Warm amber for breaks/paused.
    static let warning = Color(red: 0.961, green: 0.620, blue: 0.043)
    /// Crisp coral-red for deficit balance.
    static let negative = Color(red: 0.973, green: 0.443, blue: 0.494)
}

struct ContentView: View {
    let store: WatchStore
    @State private var punchFeedback = 0

    var body: some View {
        NavigationStack {
            TabView {
                quickPunchPage
                    .toolbar(.hidden, for: .navigationBar)
                marksListPage
                    .navigationTitle("Marks")
            }
            .tabViewStyle(.verticalPage)
        }
        .sensoryFeedback(.success, trigger: punchFeedback)
    }

    private var balanceTint: Color {
        if store.totalBalanceMinutes == 0 { return .secondary }
        return store.totalBalanceMinutes > 0 ? WatchPalette.positive : WatchPalette.negative
    }

    private var quickPunchPage: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let worked = store.workedMinutes(at: context.date)
            let progress = store.progress(at: context.date)
            let next = store.nextAction
            let status = statusBadge

            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(status.color)
                        .frame(width: 6, height: 6)
                    Text(status.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(status.color)

                    Spacer(minLength: 4)

                    Text(WatchTimeFormat.signedDuration(store.totalBalanceMinutes))
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(balanceTint)
                }
                .padding(.horizontal, 8)
                .padding(.top, 2)

                ZStack {
                    Circle()
                        .stroke(status.color.opacity(0.22), style: StrokeStyle(lineWidth: 7, lineCap: .round))

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            AngularGradient(
                                colors: progress >= 1
                                    ? [WatchPalette.aquaTeal, WatchPalette.positive]
                                    : (store.isClockedIn
                                        ? [WatchPalette.cerulean, WatchPalette.aquaTeal]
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
                        Text(WatchTimeFormat.compactDuration(worked))
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .monospacedDigit()
                        Text("\(store.todayPunches.count) marks")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 92, height: 92)

                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        store.quickPunchNow()
                    }
                    punchFeedback += 1
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: next.symbolName)
                            .font(.body.weight(.semibold))
                        Text(next.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.glassProminent)
                .tint(buttonTint(for: next))

                if let msg = store.lastStatusMessage {
                    Text(msg)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if store.isSyncing && store.lastSyncedAt == nil {
                    Text("Syncing…")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if !store.isReachable && store.pendingSyncCount > 0 {
                    Text("Offline • \(store.pendingSyncCount) queued")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(store.isReachable ? "iPhone connected" : "Offline ready")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .onChange(of: context.date) { _, _ in
                store.periodicForegroundTick()
            }
        }
    }

    private var marksListPage: some View {
        List {
            Section {
                HStack {
                    Text("Hours Bank")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(WatchTimeFormat.signedDuration(store.totalBalanceMinutes))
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
            }

            Section("Today (\(store.todayPunches.count))") {
                if store.todayPunches.isEmpty {
                    Text("No marks yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(store.todayPunches.enumerated()), id: \.offset) { index, minutes in
                        let slot = WatchSlotInfo.describe(index: index, totalCount: store.todayPunches.count)
                        HStack(spacing: 8) {
                            Image(systemName: slot.symbolName)
                                .font(.caption)
                                .foregroundStyle(slot.isClockIn ? (index == 0 ? WatchPalette.cerulean : WatchPalette.aquaTeal) : WatchPalette.warning)
                                .frame(width: 18)
                            Text(slot.title)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text(WatchTimeFormat.clock(minutes))
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                        }
                    }
                }
            }

            Section {
                if !store.todayPunches.isEmpty {
                    Button(role: .destructive) {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.undoLastMark()
                        }
                        punchFeedback += 1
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
    }

    private var statusBadge: (label: String, color: Color) {
        if store.isClockedIn {
            return (String(localized: "Working"), WatchPalette.aquaTeal)
        }
        if store.isPaused {
            return (String(localized: "Paused"), WatchPalette.warning)
        }
        if store.todayPunches.isEmpty && !store.dayStatusLabel.isEmpty {
            return (store.dayStatusLabel, WatchPalette.deepBlue)
        }
        return (String(localized: "Ready"), .secondary)
    }

    private func buttonTint(for slot: WatchSlotInfo) -> Color {
        if slot.isClockIn {
            return slot.index == 0 ? WatchPalette.cerulean : WatchPalette.aquaTeal
        } else {
            return slot.index == 1 ? WatchPalette.warning : WatchPalette.deepBlue
        }
    }
}

#Preview("Watch - Active") {
    ContentView(store: .preview())
}

#Preview("Watch - Empty") {
    ContentView(store: WatchStore())
}
