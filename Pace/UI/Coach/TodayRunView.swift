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

struct TodayRunCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var showSheet = false

    var body: some View {
        let pick = model.todayPick()
        let w = pick.workout
        let done = Coach.completedRun(for: w, model: model)
        Button { showSheet = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(pick.planContext ?? "Today's Run", systemImage: pick.planContext == nil ? "sparkles" : "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if done != nil {
                        Label("Done", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    }
                }
                HStack(spacing: 12) {
                    WorkoutKindBadge(kind: w.kind, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.title).font(.title3.weight(.semibold))
                        if w.kind == .rest {
                            Text("Take it easy today").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Text(fmt.workoutSummary(w))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                if let reason = pick.reasons.first {
                    Text(reason).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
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
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ReadinessCard(assessment: assessment)
                    WorkoutDetailContent(workout: pick.workout, completed: Coach.completedRun(for: pick.workout, model: model))

                    VStack(alignment: .leading, spacing: 10) {
                        CardHeader("Why This Workout")
                        ForEach(pick.reasons, id: \.self) { r in
                            Label(r, systemImage: r.hasPrefix("⚠︎") ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                                .font(.subheadline)
                                .foregroundStyle(r.hasPrefix("⚠︎") ? Color.orange : Color.primary)
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 12) {
                        CardHeader("Adjust")
                        if pick.planContext != nil {
                            Button { ignorePlan = true; forcing = .easy } label: {
                                Label("Swap for an Easy Run", systemImage: "arrow.triangle.2.circlepath")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                        }
                        if pick.planContext == nil {
                            HStack(spacing: 10) {
                                Button { scale = max(0.6, scale - 0.2) } label: {
                                    Label("Shorter", systemImage: "minus").frame(maxWidth: .infinity, minHeight: 44)
                                }
                                Button { scale = min(1.6, scale + 0.2) } label: {
                                    Label("Longer", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
                                }
                            }
                            .buttonStyle(.bordered)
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
                            .buttonStyle(.bordered)
                        }
                    }
                    .card()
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
