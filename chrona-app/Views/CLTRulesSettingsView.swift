import SwiftUI

struct CLTRulesSettingsView: View {
    let store: TimeTrackerStore

    var body: some View {
        Form {
            Section("Time & Night Shift") {
                Toggle(isOn: boolBinding(\.useCLTTolerance)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CLT Punch Tolerance (Art. 58 § 1º)")
                        Text("Disregard variations up to 5m per punch and 10m total daily.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: boolBinding(\.trackNightShift)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Track Night Shift Bonus (Art. 73)")
                        Text("Flag hours between 22:00–05:00 with reduced hour credit (52m30s) and post-05:00 extension (Súmula 60, II).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Break Rules & Collective Agreements") {
                Toggle(isOn: boolBinding(\.allowCollectiveReducedBreak)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ACT/CCT Reduced Break (Art. 611-A, III)")
                        Text("Allow reducing >6h intrajornada break minimum from 1h down to the 30m statutory floor.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: boolBinding(\.allowSplitBreak)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Split Intrajornada Break (STF Tema 1046)")
                        Text("Evaluate total combined pauses across the shift under collective agreement instead of a single continuous break.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: boolBinding(\.allowExtendedBreakOver2h)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Extended Break Over 2h (Art. 71 caput)")
                        Text("Suppress warnings when written or collective agreement permits breaks longer than 2 hours.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: boolBinding(\.usePreAssignedBreak)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pre-Assigned Break (Art. 74 § 2º)")
                        Text("Automatically deduct scheduled break on 2-mark days spanning the break window.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Legal Reference") {
                NavigationLink {
                    CLTReferenceView()
                } label: {
                    Label("Brazilian CLT Quick Reference", systemImage: "book.closed")
                }
            }
        }
        .formStyle(.grouped)
        .appGroupedScrollBackground()
        .navigationTitle("CLT Rules & Agreements")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func boolBinding(_ keyPath: WritableKeyPath<WorkSchedule, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.schedule[keyPath: keyPath] },
            set: { store.schedule[keyPath: keyPath] = $0 }
        )
    }
}

struct CLTReferenceView: View {
    var body: some View {
        Form {
            Section("Articles & Jurisprudence") {
                referenceRow(
                    article: "Art. 58 § 1º CLT / Súmula 366",
                    detail: String(localized: "Standard max: 8h/day, 44h/week. Tolerance: 5m/punch and 10m/day total.")
                )
                referenceRow(
                    article: "Art. 59 CLT",
                    detail: String(localized: "Overtime capped at 2h/day (+50% min) and 10h daily ceiling. Hours Bank: 6m individual, 12m ACT/CCT.")
                )
                referenceRow(
                    article: "Art. 66 CLT / OJ 355 TST",
                    detail: String(localized: "Interjornada: min 11h consecutive rest between shifts; suppressed rest owed at +50%.")
                )
                referenceRow(
                    article: "Art. 67 CLT / CF Art. 7º XV",
                    detail: String(localized: "Mandatory 24h consecutive weekly paid rest (DSR), preferentially on Sundays.")
                )
                referenceRow(
                    article: "Art. 70 CLT",
                    detail: String(localized: "Sundays and national holidays overtime counts at 100%.")
                )
                referenceRow(
                    article: "Art. 71 / § 4º & Art. 611-A, III",
                    detail: String(localized: "Intrajornada: ≥1h (>6h), ≥15m (4h–6h), max 2h. Partial suppression indemnifies only missing time at +50% (indemnity, Lei 13.467/2017 & TST Tema 23). ACT/CCT may reduce to 30m or split pauses (STF Tema 1046).")
                )
                referenceRow(
                    article: "Art. 73 CLT / Súmula 60, II TST",
                    detail: String(localized: "Urban night work (22:00–05:00): 52m30s equals 1 paid hour (+20% min), extending past 05:00 after 4h+ night shift.")
                )
                referenceRow(
                    article: "Art. 74 § 2º CLT",
                    detail: String(localized: "Allows pre-assigning the break window when employees only punch entry and exit.")
                )
            }
        }
        .formStyle(.grouped)
        .appGroupedScrollBackground()
        .navigationTitle("Brazilian CLT Quick Reference")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func referenceRow(article: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(article)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.appAccent)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#Preview("CLT Rules") {
    NavigationStack {
        CLTRulesSettingsView(store: .preview())
    }
}
