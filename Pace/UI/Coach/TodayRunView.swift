import SwiftUI

/// What the coach recommends for today: the plan's workout if a plan is active, otherwise a generated one.
struct TodayPick {
    var workout: PlannedWorkout
    var reasons: [String]
    var planContext: String?
}

extension AppModel {
    func todayPick(forcing: WorkoutKind? = nil, scale: Double = 1, ignorePlan: Bool = false) -> TodayPick {
        let a = Coach.assess(self)
        if !ignorePlan, forcing == nil, scale == 1, let plan = user.plan, !plan.isFinished,
           let w = plan.workout(on: Date()), let week = plan.week(containing: Date()) {
            var reasons: [String] = []
            if let note = w.note { reasons.append(note) }
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: plan.raceDate).day ?? 0
            let context: String
            switch plan.planKind {
            case .attempt:
                reasons.append(days == 0 ? "Attempt day. Warm up well and trust the preparation." : "\(days) day\(days == 1 ? "" : "s") to your \(plan.goal.distanceName) attempt. Each day is set from your projected form.")
                context = "\(plan.displayName) · \(days == 0 ? "Today" : "in \(days)d")"
            case .cycling:
                reasons.append("Week \(week.index + 1) of \(plan.weeks.count) · \(week.phase.name). Builds toward \(plan.targetFTP.map { "\(Int($0)) W FTP" } ?? "a higher FTP").")
                context = "FTP Builder · Week \(week.index + 1)"
            case .race:
                reasons.append("Week \(week.index + 1) of \(plan.weeks.count) · \(week.phase.name) phase. \(week.phase.focus)")
                context = "\(plan.goal.distanceName) plan · Week \(week.index + 1)"
            }
            if w.kind.isQuality && a.isFatigued && w.kind != .race {
                reasons.append("⚠︎ You're \(a.title.lowercased()) today. If legs feel heavy, swap for an easy session — consistency beats one hard day.")
            } else if a.isFatigued, let note = a.recoveryNote {
                reasons.append(note)
            }
            return TodayPick(workout: w, reasons: reasons, planContext: context)
        }
        let s = Coach.suggestToday(a, forcing: forcing, scale: scale)
        return TodayPick(workout: s.workout, reasons: s.reasons, planContext: nil)
    }
}

/// Where today's recommendation lives: a glass bar above the tab bar (iOS 26.1+), or a row in the feed.
enum TodayPlacement {
    static var usesAccessory: Bool {
        if #available(iOS 26.1, *) { return true }
        return false
    }
}

/// One-line entry to today's recommendation; the sheet holds the details.
struct TodayRunButton: View {
    var inAccessory = false
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @Environment(\.dynamicTypeSize) private var dts
    @State private var showSheet = false

    var body: some View {
        let w = model.todayPick().workout
        let done = Coach.completedRun(for: w, model: model) != nil
        Button { showSheet = true } label: {
            HStack(spacing: 8) {
                Image(systemName: done ? "checkmark.circle.fill" : w.kind.symbol)
                    .foregroundStyle(done ? Color.green : w.kind.color)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(w.title).fontWeight(.semibold).layoutPriority(1)
                if w.kind != .rest, !dts.isAccessibilitySize {
                    Text(fmt.workoutSummary(w, targets: false)).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 8)
                if !dts.isAccessibilitySize {
                    Text(done ? "Done" : "Today").foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.up").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .font(.subheadline)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(maxHeight: inAccessory ? .infinity : nil)
            .frame(minHeight: inAccessory ? 0 : 48)
            .background(inAccessory ? Color.clear : Color.cardBackground, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(done ? "Done today" : "Today"): \(w.title)")
        .accessibilityHint("Shows today's recommended workout")
        .sheet(isPresented: $showSheet) { TodayRunSheet() }
    }
}

struct TodayRunSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var forcing: WorkoutKind?
    @State private var scale = 1.0
    @State private var ignorePlan = false

    var body: some View {
        let pick = model.todayPick(forcing: forcing, scale: scale, ignorePlan: ignorePlan)
        let assessment = Coach.assess(model)
        let completed = Coach.completedRun(for: pick.workout, model: model)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    WorkoutDetailContent(workout: pick.workout, completed: completed)

                    if completed == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            CardHeader("Adjust")
                            if pick.planContext != nil {
                                Button { ignorePlan = true; forcing = .easy } label: {
                                    Label("Swap for an Easy Run", systemImage: "arrow.triangle.2.circlepath")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .glassButton()
                            }
                            if pick.planContext == nil {
                                HStack(spacing: 12) {
                                    Button { scale = max(0.6, scale - 0.2) } label: {
                                        Label("Shorter", systemImage: "minus").frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                    Button { scale = min(1.6, scale + 0.2) } label: {
                                        Label("Longer", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                }
                                .glassButton()
                                Menu {
                                    Button("Coach's Pick", systemImage: "sparkles") { forcing = nil; scale = 1 }
                                    Divider()
                                    ForEach(WorkoutKind.selectable) { k in
                                        Button(k.name, systemImage: k.symbol) { forcing = k }
                                    }
                                } label: {
                                    Label("Choose a Different Workout", systemImage: "list.bullet")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .glassButton()
                            }
                        }
                        .card()
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        CardHeader("Why This Workout")
                        ForEach(pick.reasons, id: \.self) { r in
                            Label(r, systemImage: r.hasPrefix("⚠︎") ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                                .font(.subheadline)
                                .foregroundStyle(r.hasPrefix("⚠︎") ? Color.orange : Color.primary)
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    .card()

                    ReadinessCard(assessment: assessment)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .activityDestinations()
        }
    }
}

struct ReadinessCard: View {
    let assessment: RunnerAssessment
    @Environment(\.fmt) private var fmt

    var body: some View {
        let a = assessment
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: a.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(a.color.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Readiness").font(.caption).foregroundStyle(.secondary)
                    Text(a.title).font(.title3.weight(.bold))
                }
            }
            Text(a.message).font(.subheadline).foregroundStyle(.secondary)
            StatRow {
                StatTile(label: "Last Run", value: a.daysSinceLastRun.map { $0 == 0 ? "Today" : "\($0)d ago" } ?? "–")
                StatTile(label: "Weekly Avg", value: fmt.distance(a.weeklyAvg4, decimals: 0), unit: fmt.distLabel)
                StatTile(label: "Form", value: a.form.map { "\(Int($0.rounded()))" } ?? "–")
                StatTile(label: "VDOT", value: String(format: "%.1f", a.vdot))
            }
            if a.sleepLast != nil || a.hrvToday != nil || a.rhrToday != nil {
                Divider()
                StatRow {
                    StatTile(label: "Sleep", value: a.sleepLast.map { String(format: "%.1f", $0) } ?? "–", unit: a.sleepLast == nil ? nil : "h")
                    StatTile(label: "HRV", value: a.hrvToday.map { "\(Int($0.rounded()))" } ?? "–", unit: a.hrvToday == nil ? nil : "ms")
                    StatTile(label: "Resting HR", value: a.rhrToday.map { "\(Int($0.rounded()))" } ?? "–", unit: a.rhrToday == nil ? nil : "bpm")
                }
                if !a.recoverySignals.isEmpty {
                    Text(a.recoverySignals.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }
}
