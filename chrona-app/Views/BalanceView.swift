import SwiftUI
import Charts

struct BalanceView: View {
    let store: TimeTrackerStore

    @State private var selectedRange: BalanceRange = .month
    @State private var editingEntry: WorkEntry?

    var body: some View {
        NavigationStack {
            let evals = store.evaluations(in: selectedRange)
            let summary = CLTRulesEngine.summarize(evaluations: evals)

            ScrollView {
                VStack(spacing: 20) {
                    Picker("Period", selection: $selectedRange) {
                        ForEach(BalanceRange.allCases) { range in
                            Text(range.localizedTitle).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)

                    balanceHeroCard(summary: summary)
                    chartCard(evaluations: evals)
                    breakdownGrid(summary: summary)

                    if !evals.isEmpty {
                        dailyBreakdownCard(evaluations: evals)
                    } else {
                        ContentUnavailableView(
                            "No Records in Period",
                            systemImage: "chart.bar.xaxis",
                            description: Text("Log workdays in Today or History to calculate your CLT hours balance.")
                        )
                        .appCard()
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .background(Color.appCanvasBackground)
            .navigationTitle("Balance")
            .sheet(item: $editingEntry) { entry in
                EntryEditorSheet(store: store, date: entry.date, existingEntry: entry)
            }
        }
    }

    private func balanceHeroCard(summary: BalanceSummary) -> some View {
        let isPositive = summary.totalBalanceMinutes >= 0
        let accent: Color = summary.totalBalanceMinutes == 0 ? .secondary : (isPositive ? .appPositive : .appNegative)

        return VStack(spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("HOURS BANK")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .tracking(0.8)

                    Text(TimeFormatter.signedDuration(summary.totalBalanceMinutes))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)

                    Text(completedDaysLabel(count: summary.daysCount, range: selectedRange))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: isPositive ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(accent.opacity(0.85))
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total Worked")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(TimeFormatter.duration(summary.totalWorkedMinutes))
                        .font(.headline)
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Total Expected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(TimeFormatter.duration(summary.totalExpectedMinutes))
                        .font(.headline)
                        .monospacedDigit()
                }
            }
        }
        .appCard(cornerRadius: 24, padding: 20)
    }

    private func chartCard(evaluations: [DailyEvaluation]) -> some View {
        let chronological = Array(evaluations.reversed().suffix(14))
        let targetHours = Double(store.schedule.standardDailyMinutes) / 60.0

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Daily Worked Hours")
                        .font(.headline)
                    Text("Dashed line shows standard CLT target (\(TimeFormatter.duration(store.schedule.standardDailyMinutes)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if chronological.isEmpty {
                Text("No chart data yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart {
                    RuleMark(y: .value("Goal", targetHours))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))

                    ForEach(chronological, id: \.dateKey) { eval in
                        BarMark(
                            x: .value("Day", eval.date, unit: .day),
                            y: .value("Hours", Double(eval.workedMinutes) / 60.0),
                            width: .ratio(0.68)
                        )
                        .foregroundStyle(barColor(for: eval))
                        .cornerRadius(6)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.10))
                        AxisValueLabel {
                            if let hours = value.as(Double.self) {
                                Text("\(Int(hours))h")
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                            .foregroundStyle(Color.primary.opacity(0.10))
                        AxisValueLabel(centered: true) {
                            if let date = value.as(Date.self) {
                                Text(date.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2)
                                    .fixedSize()
                            }
                        }
                    }
                }
                .frame(height: 210)

                HStack(spacing: 14) {
                    legendDot(color: .appPositive, label: "Overtime")
                    legendDot(color: .appAccent, label: "On Target / Tol.")
                    legendDot(color: .appNegative, label: "Deficit")
                    legendDot(color: .appWarning, label: "CLT Alert")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .appCard(cornerRadius: 20, padding: 16)
    }

    private func breakdownGrid(summary: BalanceSummary) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ]

        return LazyVGrid(columns: columns, spacing: 12) {
            MetricTile(
                title: String(localized: "Overtime 50%"),
                value: TimeFormatter.duration(summary.overtime50Minutes),
                subtitle: String(localized: "Weekdays & Saturdays"),
                symbol: "plus.circle.fill",
                tint: .appPositive,
                isNested: false
            )

            MetricTile(
                title: String(localized: "Overtime 100%"),
                value: TimeFormatter.duration(summary.overtime100Minutes),
                subtitle: String(localized: "Sundays & holidays"),
                symbol: "star.circle.fill",
                tint: .appSecondaryAccent,
                isNested: false
            )

            MetricTile(
                title: String(localized: "Deficit / Delays"),
                value: TimeFormatter.duration(summary.deficitMinutes),
                subtitle: String(localized: "To compensate"),
                symbol: "minus.circle.fill",
                tint: .appNegative,
                isNested: false
            )

            MetricTile(
                title: String(localized: "Tolerance Days"),
                value: "\(summary.toleranceAbsorbedDays)",
                subtitle: String(localized: "Art. 58 § 1º (5/10m)"),
                symbol: "checkmark.seal.fill",
                tint: .appAccent,
                isNested: false
            )

            if summary.nightClockMinutes > 0 {
                MetricTile(
                    title: String(localized: "Night Hours (Art. 73)"),
                    value: TimeFormatter.duration(summary.nightClockMinutes),
                    subtitle: String(localized: "+\(TimeFormatter.duration(summary.nightReducedBonusMinutes)) bonus"),
                    symbol: "moon.stars.fill",
                    tint: .appDeepBlue,
                    isNested: false
                )
            }

            if summary.suppressedBreakMinutes > 0 {
                MetricTile(
                    title: String(localized: "Break Indemnity 50%"),
                    value: TimeFormatter.duration(summary.suppressedBreakMinutes),
                    subtitle: String(localized: "Art. 71 § 4º (indemnity)"),
                    symbol: "cup.and.saucer.fill",
                    tint: .appWarning,
                    isNested: false
                )
            }

            if summary.interjornadaDeficitMinutes > 0 {
                MetricTile(
                    title: String(localized: "Interjornada Deficit"),
                    value: TimeFormatter.duration(summary.interjornadaDeficitMinutes),
                    subtitle: String(localized: "Art. 66 / OJ 355 (+50%)"),
                    symbol: "bed.double.fill",
                    tint: .appNegative,
                    isNested: false
                )
            }

            if summary.alertDaysCount > 0 {
                MetricTile(
                    title: String(localized: "CLT Warnings"),
                    value: "\(summary.alertDaysCount)",
                    subtitle: String(localized: "Art. 71 / 59 / 66"),
                    symbol: "exclamationmark.triangle.fill",
                    tint: .appWarning,
                    isNested: false
                )
            }
        }
    }

    private func dailyBreakdownCard(evaluations: [DailyEvaluation]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily Breakdown")
                .font(.headline)

            ForEach(evaluations, id: \.dateKey) { eval in
                Button {
                    if let entry = store.entry(for: eval.dateKey) {
                        editingEntry = entry
                    }
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(eval.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)

                                if eval.hasWarnings {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color.appWarning)
                                }
                            }

                            Text("Worked \(TimeFormatter.duration(eval.workedMinutes)) • Break \(TimeFormatter.duration(eval.breakMinutes))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        BalancePill(
                            minutes: eval.balanceMinutes,
                            toleranceApplied: eval.toleranceApplied,
                            compact: true
                        )
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.appSubtleFill)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .appCard(cornerRadius: 20, padding: 16)
    }

    private func barColor(for eval: DailyEvaluation) -> Color {
        if eval.hasWarnings { return .appWarning }
        if eval.balanceMinutes > 0 { return .appPositive }
        if eval.balanceMinutes < 0 { return .appNegative }
        return .appAccent
    }

    private func completedDaysLabel(count: Int, range: BalanceRange) -> String {
        switch range {
        case .week: String(localized: "\(count) completed days this week")
        case .month: String(localized: "\(count) completed days this month")
        case .all: String(localized: "\(count) completed days total")
        }
    }

    private func legendDot(color: Color, label: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
        }
    }
}

#Preview("Balance - Light") {
    BalanceView(store: .preview())
        .preferredColorScheme(.light)
}

#Preview("Balance - Dark") {
    BalanceView(store: .preview())
        .preferredColorScheme(.dark)
}
