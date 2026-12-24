import SwiftUI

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
        return store.totalBalanceMinutes > 0 ? .green : .red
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
                        .stroke(status.color.opacity(0.2), style: StrokeStyle(lineWidth: 7, lineCap: .round))

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            progress >= 1 ? Color.green : status.color,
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
                } else {
                    Text(store.isReachable ? "iPhone connected" : "Offline ready")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 12)
            .padding(.bottom, 4)
        }
    }

    private var marksListPage: some View {
        List {
            Section {
                HStack {
                    Text("Banco de Horas")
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
                                .foregroundStyle(slot.isClockIn ? Color.teal : Color.orange)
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
                        store.pendingSyncCount > 0 ? "Sync (\(store.pendingSyncCount) queued)" : "Sync iPhone",
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                }
            }
        }
    }

    private var statusBadge: (label: String, color: Color) {
        if store.isClockedIn {
            return ("Working", Color(red: 0.0, green: 0.65, blue: 0.70))
        }
        if store.isPaused {
            return ("Paused", .orange)
        }
        return ("Ready", .secondary)
    }

    private func buttonTint(for slot: WatchSlotInfo) -> Color {
        if slot.isClockIn {
            return slot.index == 0 ? Color(red: 0.0, green: 0.49, blue: 0.55) : .blue
        } else {
            return slot.index == 1 ? Color(red: 0.85, green: 0.45, blue: 0.0) : .indigo
        }
    }
}

#Preview("Watch - Active") {
    ContentView(store: .preview())
}

#Preview("Watch - Empty") {
    ContentView(store: WatchStore())
}
