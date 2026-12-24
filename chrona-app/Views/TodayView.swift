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
                        todayTimelineCard(entry: entry)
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
                        .help("Manually edit today's punches")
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
                            ? "of \(TimeFormatter.duration(eval.expectedMinutes)) scheduled"
                            : "Day off / non-working day"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                DayProgressRing(
                    progress: progress,
                    tint: progress >= 1 ? .appPositive : statusInfo.color,
                    lineWidth: 12,
                    centerLabel: "\(Int((min(progress, 9.99) * 100).rounded()))%",
                    centerSublabel: progress >= 1 ? "Goal met" : "Progress"
                )
                .frame(width: 112, height: 112)
            }

            Divider()

            HStack(spacing: 12) {
                MetricTile(
                    title: "Break",
                    value: TimeFormatter.duration(eval.breakMinutes),
                    subtitle: store.schedule.window(for: Date()).map {
                        "Goal: \(TimeFormatter.duration($0.breakMinutes))"
                    } ?? "No minimum",
                    symbol: "cup.and.saucer.fill",
                    tint: .orange
                )

                MetricTile(
                    title: eval.isComplete ? "Today Balance" : "Expected Out",
                    value: eval.isComplete
                        ? TimeFormatter.signedDuration(eval.balanceMinutes)
                        : (eval.expectedClockOutMinutes.map { TimeFormatter.clock($0) } ?? "--:--"),
                    subtitle: eval.isComplete
                        ? (eval.toleranceApplied ? "Art. 58 tolerance" : "Net delta")
                        : (remaining > 0 ? "\(TimeFormatter.duration(remaining)) left" : "Target reached"),
                    symbol: eval.isComplete ? "scale.3d" : "clock.badge.checkmark.fill",
                    tint: eval.isComplete
                        ? (eval.balanceMinutes >= 0 ? .appPositive : .appNegative)
                        : .appAccent
                )
            }
        }
        .appCard(cornerRadius: 24, padding: 20)
    }

    private func actionControls(entry: WorkEntry) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                if let next = entry.nextExpectedPunch {
                    Button {
                        withAnimation(.snappy(duration: 0.3)) {
                            store.recordPunchNow(next)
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
                } else {
                    Button {
                        showEditor = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3.weight(.semibold))
                            Text("Day Complete — Edit Punches")
                                .font(.headline)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("primary-punch", in: glassNamespace)
                }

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
                    .help("Undo last punch")
                    .accessibilityLabel("Undo last punch")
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

    private func todayTimelineCard(entry: WorkEntry) -> some View {
        let window = store.schedule.window(for: Date())

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Today's Punches")
                    .font(.headline)
                Spacer()
                Button("Adjust") {
                    showEditor = true
                }
                .font(.subheadline.weight(.medium))
            }

            VStack(spacing: 10) {
                ForEach(PunchType.allCases) { type in
                    let actual = entry.punch(of: type)?.minutesFromMidnight
                    let scheduled = scheduledMinutes(for: type, in: window)

                    HStack(spacing: 12) {
                        Image(systemName: type.symbolName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(actual != nil ? Color.appAccent : .secondary)
                            .frame(width: 30, height: 30)
                            .background(
                                Circle()
                                    .fill((actual != nil ? Color.appAccent : Color.secondary).opacity(0.12))
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(type.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(scheduled.map { "Scheduled \(TimeFormatter.clock($0)) • \(type.portugueseHint)" } ?? type.portugueseHint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let actual {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(TimeFormatter.clock(actual))
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)

                                if let scheduled {
                                    let diff = actual - scheduled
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
                                }
                            }
                        } else {
                            Text("--:--")
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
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
                Text("Break / Weekly")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(TimeFormatter.duration(s.breakDurationMinutes)) • \(TimeFormatter.duration(s.weeklyMinutes))/wk")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
        .appCard(cornerRadius: 18, padding: 14)
    }

    private func scheduledMinutes(for type: PunchType, in window: DayScheduleWindow?) -> Int? {
        guard let window else { return nil }
        switch type {
        case .clockIn: return window.startMinutes
        case .breakStart: return window.breakStartMinutes
        case .breakEnd: return window.breakEndMinutes
        case .clockOut: return window.endMinutes
        }
    }

    private func statusDisplay(for entry: WorkEntry) -> (label: String, color: Color) {
        if entry.status != .normal {
            return (entry.status.title, .blue)
        }
        if entry.isComplete {
            return ("Shift Completed", .appPositive)
        }
        if entry.isOnBreakNow {
            return ("On Break", .orange)
        }
        if entry.isClockedInNow {
            return ("Working", .appAccent)
        }
        return ("Not Started", .secondary)
    }

    private func buttonTint(for punch: PunchType) -> Color {
        switch punch {
        case .clockIn: .appAccent
        case .breakStart: Color(red: 0.85, green: 0.45, blue: 0.0)
        case .breakEnd: .blue
        case .clockOut: .indigo
        }
    }
}
