import SwiftUI

struct TodayView: View {
    let store: TimeTrackerStore
    @Binding var appearanceMode: AppearanceMode
    let onOpenBalance: () -> Void

    @State private var showEditor = false
    @State private var punchFeedbackTrigger = 0
    @Namespace private var glassNamespace

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let entry = store.todayEntry
                let eval = store.evaluation(for: entry, referenceDate: context.date)
                let overall = store.overallBalanceSummary()

                ScrollView {
                    VStack(spacing: 20) {
                        if let actionMessage = NotificationManager.shared.lastActionMessage {
                            notificationConfirmationBanner(message: actionMessage)
                        }

                        if store.isTodaySilenced {
                            silencedTodayBanner(entry: entry)
                        }

                        heroCard(entry: entry, eval: eval)
                        actionControls(entry: entry)

                        if !eval.notices.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("CLT Notices")
                                    .font(.headline)
                                    .padding(.horizontal, 4)

                                ForEach(eval.notices) { notice in
                                    CLTNoticeBanner(notice: notice)
                                }
                            }
                        }

                        quickBalanceCard(summary: overall)
                        todayTimelineCard(entry: entry, eval: eval)
                        scheduleSummaryCard()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 820)
                    .frame(maxWidth: .infinity)
                }
                .background(Color.appCanvasBackground)
                .navigationTitle("Today")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showEditor = true
                        } label: {
                            Label("Edit Day", systemImage: "square.and.pencil")
                        }
                        .help("Manually edit today's time marks")
                    }

                    #if os(iOS)
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    #endif

                    ToolbarItem(placement: .primaryAction) {
                        ThemeSwitcherButton(appearanceMode: $appearanceMode)
                    }
                }
                .sheet(isPresented: $showEditor) {
                    EntryEditorSheet(
                        store: store,
                        date: Date(),
                        existingEntry: store.entry(for: store.todayKey)
                    )
                }
                .sensoryFeedback(.impact(weight: .medium), trigger: punchFeedbackTrigger)
            }
        }
    }

    private func silencedTodayBanner(entry: WorkEntry) -> some View {
        let period = store.timeOffPeriod(on: store.todayKey)
        let title = period?.kind.title ?? entry.status.title
        let tint: Color = (period?.kind == .vacation || entry.status == .vacation) ? .appSecondaryAccent : .appDeepBlue
        let subtitle = period.map { "\($0.formattedRange()) • Notifications silenced" } ?? "Notifications silenced today"

        return HStack(spacing: 12) {
            Image(systemName: "bell.slash.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title) • Notifications Silenced")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tint.opacity(0.12))
        )
    }

    private func notificationConfirmationBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.badge.fill")
                .foregroundStyle(Color.appAccent)
            Text(message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    NotificationManager.shared.lastActionMessage = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appAccent.opacity(0.12))
        )
    }

    private func heroCard(entry: WorkEntry, eval: DailyEvaluation) -> some View {
        let progress: Double = {
            guard eval.expectedMinutes > 0 else { return eval.workedMinutes > 0 ? 1 : 0 }
            return Double(eval.workedMinutes) / Double(eval.expectedMinutes)
        }()

        let statusInfo = statusDisplay(for: entry)
        let remaining = max(0, eval.expectedMinutes - eval.workedMinutes)

        return VStack(spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusInfo.color)
                            .frame(width: 8, height: 8)
                        Text(statusInfo.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusInfo.color)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(statusInfo.color.opacity(0.14)))

                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)

                    Text(TimeFormatter.compactClockDuration(eval.workedMinutes))
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Text(
                        eval.expectedMinutes > 0
                            ? "of \(TimeFormatter.duration(eval.expectedMinutes)) scheduled • \(entry.punches.count) marks"
                            : "Day off / non-working day"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                DayProgressRing(
                    progress: progress,
                    tint: progress >= 1 ? .appSecondaryAccent : statusInfo.color,
                    secondaryTint: progress >= 1 ? .appPositive : (entry.isClockedInNow ? .appSecondaryAccent : nil),
                    lineWidth: 12,
                    centerLabel: "\(Int((min(progress, 9.99) * 100).rounded()))%",
                    centerSublabel: progress >= 1 ? "Goal met" : "Progress"
                )
                .frame(width: 112, height: 112)
            }

            Divider()

            HStack(spacing: 12) {
                MetricTile(
                    title: eval.breakCount > 1 ? "Breaks (\(eval.breakCount))" : "Break",
                    value: TimeFormatter.duration(eval.breakMinutes),
                    subtitle: eval.usedPreAssignedBreak
                        ? "Pre-assigned (Art. 74)"
                        : (eval.suppressedBreakMinutes > 0
                            ? "Suppressed \(TimeFormatter.duration(eval.suppressedBreakMinutes))"
                            : (store.schedule.window(for: Date()).map {
                                "Goal: \(TimeFormatter.duration($0.breakMinutes))"
                            } ?? "No minimum")),
                    symbol: "cup.and.saucer.fill",
                    tint: .appWarning
                )

                MetricTile(
                    title: entry.isClockedInNow ? "Expected Out" : (entry.isComplete && !entry.punches.isEmpty ? "Today Balance" : "Remaining"),
                    value: entry.isClockedInNow
                        ? (eval.expectedClockOutMinutes.map { TimeFormatter.clock($0) } ?? "--:--")
                        : (entry.isComplete && !entry.punches.isEmpty
                            ? TimeFormatter.signedDuration(eval.balanceMinutes)
                            : TimeFormatter.duration(remaining)),
                    subtitle: entry.isClockedInNow
                        ? (remaining > 0 ? "\(TimeFormatter.duration(remaining)) left" : "Target reached")
                        : (entry.isComplete && !entry.punches.isEmpty
                            ? (eval.toleranceApplied ? "Art. 58 tolerance" : "Net delta")
                            : "Scheduled today"),
                    symbol: entry.isClockedInNow ? "clock.badge.checkmark.fill" : "scale.3d",
                    tint: entry.isClockedInNow
                        ? .appAccent
                        : (entry.isComplete && !entry.punches.isEmpty
                            ? (eval.balanceMinutes >= 0 ? .appPositive : .appNegative)
                            : .secondary)
                )
            }
        }
        .appCard(cornerRadius: 24, padding: 20)
    }

    private func actionControls(entry: WorkEntry) -> some View {
        let next = entry.nextPunchSlot

        return GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.snappy(duration: 0.3)) {
                        _ = store.addTimeMarkNow()
                    }
                    punchFeedbackTrigger += 1
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: next.symbolName)
                            .font(.title3.weight(.semibold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(next.title)
                                .font(.headline)
                            Text(next.portugueseHint)
                                .font(.caption2)
                                .opacity(0.85)
                        }
                        Spacer(minLength: 0)
                        Text(TimeFormatter.clock(TimeFormatter.minutes(from: Date())))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .opacity(0.9)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(buttonTint(for: next))
                .glassEffectID("primary-punch", in: glassNamespace)

                if !entry.punches.isEmpty {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            store.undoLastTodayPunch()
                        }
                        punchFeedbackTrigger += 1
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.body.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .padding(12)
                    }
                    .buttonStyle(.glass)
                    .help("Undo last time mark")
                    .accessibilityLabel("Undo last time mark")
                    .glassEffectID("undo-punch", in: glassNamespace)
                }
            }
        }
    }

    private func quickBalanceCard(summary: BalanceSummary) -> some View {
        Button {
            onOpenBalance()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill((summary.totalBalanceMinutes >= 0 ? Color.appPositive : Color.appNegative).opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: "chart.bar.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(summary.totalBalanceMinutes >= 0 ? Color.appPositive : Color.appNegative)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Hours Bank")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Banco de Horas • \(summary.daysCount) days")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                BalancePill(minutes: summary.totalBalanceMinutes)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .appCard(cornerRadius: 20, padding: 14)
        }
        .buttonStyle(.plain)
    }

    private func todayTimelineCard(entry: WorkEntry, eval: DailyEvaluation) -> some View {
        let sorted = entry.sortedPunches
        let window = store.schedule.window(for: Date())

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Today's Time Marks")
                        .font(.headline)
                    Text(sorted.isEmpty ? "No marks recorded yet" : "\(sorted.count) recorded • Supports 6, 8+ marks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Edit") {
                    showEditor = true
                }
                .font(.subheadline.weight(.medium))
            }

            if sorted.isEmpty {
                let defaultSlots: [(String, String, Int?, String)] = [
                    ("Clock In", "Entrada", window?.startMinutes, "sunrise.fill"),
                    ("Break Start", "Início Intervalo", window?.breakStartMinutes, "cup.and.saucer.fill"),
                    ("Break End", "Fim Intervalo", window?.breakEndMinutes, "arrow.uturn.forward.circle.fill"),
                    ("Clock Out", "Saída", window?.endMinutes, "sunset.fill")
                ]

                VStack(spacing: 10) {
                    ForEach(Array(defaultSlots.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 12) {
                            Image(systemName: item.3)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.secondary.opacity(0.12)))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.0)
                                    .font(.subheadline.weight(.medium))
                                Text(item.2.map { "Scheduled \(TimeFormatter.clock($0)) • \(item.1)" } ?? item.1)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text("--:--")
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.appSubtleFill)
                        )
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { index, punch in
                        let slot = PunchSlotInfo.describe(
                            index: index,
                            totalCount: sorted.count,
                            isDayComplete: entry.isComplete
                        )
                        let scheduled = scheduledMinutes(forIndex: index, total: sorted.count, in: window)

                        let rowTint: Color = slot.isClockIn
                            ? (index == 0 ? .appAccent : .appSecondaryAccent)
                            : (index == sorted.count - 1 && entry.isComplete ? .appDeepBlue : .appWarning)

                        HStack(spacing: 12) {
                            Image(systemName: slot.symbolName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(rowTint)
                                .frame(width: 30, height: 30)
                                .background(
                                    Circle()
                                        .fill(rowTint.opacity(0.14))
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(scheduled.map { "Scheduled \(TimeFormatter.clock($0)) • \(slot.portugueseHint)" } ?? slot.portugueseHint)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(TimeFormatter.clock(punch.minutesFromMidnight))
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)

                                if let scheduled {
                                    let diff = punch.minutesFromMidnight - scheduled
                                    if diff != 0 {
                                        Text("\(diff > 0 ? "+" : "")\(diff)m")
                                            .font(.caption2.weight(.medium))
                                            .monospacedDigit()
                                            .foregroundStyle(abs(diff) <= 5 && store.schedule.useCLTTolerance ? Color.secondary : .orange)
                                    } else {
                                        Text("On time")
                                            .font(.caption2)
                                            .foregroundStyle(Color.appPositive)
                                    }
                                } else if index > 0 {
                                    let span = punch.minutesFromMidnight - sorted[index - 1].minutesFromMidnight
                                    if span > 0 {
                                        Text(slot.isClockIn ? "Break \(TimeFormatter.duration(span))" : "Worked \(TimeFormatter.duration(span))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.appSubtleFill)
                        )
                    }
                }
            }
        }
        .appCard(cornerRadius: 20, padding: 16)
    }

    private func scheduleSummaryCard() -> some View {
        let s = store.schedule
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Configured Schedule")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(TimeFormatter.clock(s.startMinutes)) – \(TimeFormatter.clock(s.endMinutes))")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("Alerts / Weekly")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Image(systemName: s.notificationsEnabled ? "bell.badge.fill" : "bell.slash")
                        .font(.caption)
                        .foregroundStyle(s.notificationsEnabled ? Color.appAccent : .secondary)
                    Text("\(TimeFormatter.duration(s.weeklyMinutes))/wk")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
        }
        .appCard(cornerRadius: 18, padding: 14)
    }

    private func scheduledMinutes(forIndex index: Int, total: Int, in window: DayScheduleWindow?) -> Int? {
        guard let window, total <= 4 else { return nil }
        switch index {
        case 0: return window.startMinutes
        case 1: return total == 2 ? nil : window.breakStartMinutes
        case 2: return window.breakEndMinutes
        case 3: return window.endMinutes
        default: return nil
        }
    }

    private func statusDisplay(for entry: WorkEntry) -> (label: String, color: Color) {
        if entry.status != .normal {
            return (entry.status.title, .appDeepBlue)
        }
        if entry.isClockedInNow {
            return ("Working", .appAccent)
        }
        if entry.isOnBreakNow {
            let count = entry.punches.count
            return (count >= 4 ? "Paused (\(count) marks)" : "On Break", .appWarning)
        }
        return ("Not Started", .secondary)
    }

    private func buttonTint(for slot: PunchSlotInfo) -> Color {
        if slot.isClockIn {
            return slot.index == 0 ? .appAccent : .appSecondaryAccent
        } else {
            return slot.index == 1 ? .appWarning : .appDeepBlue
        }
    }
}
