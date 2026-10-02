import Charts
import SwiftUI

// MARK: Training tab card

struct PlanSummaryCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var showBuilder = false
    @State private var builderMode: PlanBuilderView.Mode = .race

    var body: some View {
        Group {
            if let plan = model.user.plan, !plan.isFinished {
                active(plan)
            } else {
                empty
            }
        }
        .sheet(isPresented: $showBuilder) { PlanBuilderView(mode: builderMode) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                WorkoutKindBadge(kind: .race, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Training Plans").font(.headline)
                    Text("Race plans · PR attempts · Cycling").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Text("Built from your own data: fitness, recent volume, fatigue, sleep and HRV. Hard days move automatically when you're not recovered.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { builderMode = .race; showBuilder = true } label: {
                Label("Create a Plan", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            Button { builderMode = .attempt; showBuilder = true } label: {
                Label("Go for a PR", systemImage: "trophy").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
        .card()
    }

    private func active(_ plan: TrainingPlan) -> some View {
        let week = plan.week(containing: Date()) ?? plan.weeks.first!
        let adherence = Coach.adherence(plan, model: model)
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: plan.raceDate).day ?? 0
        let subtitle: String = switch plan.planKind {
        case .attempt: days > 0 ? "Attempt in \(days) day\(days == 1 ? "" : "s") · \(plan.raceDate.formatted(.dateTime.weekday(.wide)))" : "Attempt day"
        case .cycling: "Week \(week.index + 1) of \(plan.weeks.count) · \(week.phase.name)" + (plan.targetFTP.map { " · → \(Int($0)) W" } ?? "")
        case .race: "Week \(week.index + 1) of \(plan.weeks.count) · \(week.phase.name) · \(days > 0 ? "\(days) days to race" : "Race week")"
        }
        return VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: Route.plan) {
                HStack(spacing: 12) {
                    WorkoutKindBadge(kind: plan.planKind == .cycling ? .ftpTest : .race, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.displayName).font(.headline)
                        Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if adherence.due > 0 {
                        GoalRing(progress: Double(adherence.done) / Double(adherence.due), size: 44, lineWidth: 5, color: .green)
                    }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            Divider()
            ForEach(week.workouts) { w in
                PlanDayRow(workout: w, compact: true)
            }
        }
        .card()
    }
}

struct PlanDayRow: View {
    let workout: PlannedWorkout
    var compact = false
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let cal = Calendar.current
        let done = Coach.completedRun(for: workout, model: model)
        let isPast = workout.date < cal.startOfDay(for: Date())
        let isToday = cal.isDateInToday(workout.date)
        NavigationLink(value: Route.plannedWorkout(workout)) {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(workout.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(.semibold))
                    Text(workout.date.formatted(.dateTime.day())).font(.subheadline.weight(.bold)).monospacedDigit()
                }
                .foregroundStyle(isToday ? Color.brand : .secondary)
                .frame(width: 36)
                WorkoutKindBadge(kind: workout.kind, size: compact ? 28 : 34)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(workout.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if workout.note != nil {
                            Image(systemName: "arrow.triangle.2.circlepath").font(.caption2).foregroundStyle(Color.brand)
                                .accessibilityLabel("Adjusted by the coach")
                        }
                    }
                    if workout.kind != .rest {
                        Text(fmt.workoutSummary(workout, targets: !compact))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if workout.kind != .rest {
                    if done != nil {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Completed")
                    } else if isPast {
                        Image(systemName: "xmark.circle").foregroundStyle(.secondary).accessibilityLabel("Missed")
                    } else if isToday {
                        Text("Today").font(.caption.weight(.bold)).foregroundStyle(Color.brand)
                    }
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .opacity(workout.kind == .rest ? 0.7 : 1)
    }
}

// MARK: Builder

struct PlanBuilderView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case race, attempt, cycling
        var id: String { rawValue }
        var name: String {
            switch self {
            case .race: "Race Plan"
            case .attempt: "PR Attempt"
            case .cycling: "Cycling"
            }
        }
    }

    @State var mode: Mode = .race
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var pending: TrainingPlan?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Plan type", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                switch mode {
                case .race: RacePlanSections(commit: commit)
                case .attempt: AttemptSections(commit: commit)
                case .cycling: CyclingSections(commit: commit)
                }
            }
            .navigationTitle("New Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Replace your current plan?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("Replace Plan", role: .destructive) { if let p = pending { save(p) } }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text("Your completed workouts stay in your history.")
            }
        }
    }

    private func commit(_ plan: TrainingPlan) {
        if let current = model.user.plan, !current.isFinished { pending = plan } else { save(plan) }
    }

    private func save(_ plan: TrainingPlan) {
        model.user.plan = plan
        model.adaptPlan()
        WatchWorkouts.planChanged(model)
        dismiss()
    }
}

/// Shared "Create" button row.
private struct CreateButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Section {
            Button(action: action) {
                Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }
}

private struct TimeWheels: View {
    @Binding var h: Int
    @Binding var m: Int
    @Binding var s: Int
    var body: some View {
        HStack(spacing: 0) {
            wheel("h", $h, 0...6)
            wheel("m", $m, 0...59)
            wheel("s", $s, 0...59)
        }
        .frame(height: 120)
    }
    private func wheel(_ unit: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        Picker(unit, selection: value) {
            ForEach(Array(range), id: \.self) { Text("\($0) \(unit)").tag($0) }
        }
        .pickerStyle(.wheel)
    }
}

private struct ReadinessSection: View {
    let a: RunnerAssessment
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: a.symbol).foregroundStyle(a.color)
            Text(a.title).font(.headline)
            Spacer()
            if let f = a.form { Text("Form \(Coach.signed(f))").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
        }
        Text(a.message).font(.footnote).foregroundStyle(.secondary)
        if !a.recoverySignals.isEmpty {
            Text(a.recoverySignals.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: Race plan

private struct RacePlanSections: View {
    let commit: (TrainingPlan) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var race = RaceDistance.planDistances[0]
    @State private var weeks = 8
    @State private var weeksTouched = false
    @State private var runsPerWeek = 4
    @State private var longDay = 1
    @State private var startDate = Date()
    @State private var goalKind: PlanGoalKind = .current
    @State private var h = 0
    @State private var m = 25
    @State private var s = 0

    var body: some View {
        let a = Coach.assess(model)
        let pr = race.effortID.flatMap { model.insights.bestEfforts[$0]?.first?.value }
        let recommended = Coach.recommendedWeeks(race, a)
        let target = Coach.targetTime(race, kind: goalKind, custom: Double(h * 3600 + m * 60 + s), a: a, pr: pr)
        let predicted = RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)
        let cal = Calendar.current
        let firstWeek = Coach.planWeekStart(for: startDate, longRunWeekday: longDay)
        let raceDate = cal.date(byAdding: .day, value: 7 * weeks - 1, to: firstWeek)

        Section("Race Distance") {
            Picker("Distance", selection: $race) {
                ForEach(RaceDistance.planDistances) { Text($0.name == "Half Marathon" ? "Half" : $0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: race, initial: true) { _, r in
                if !weeksTouched { weeks = Coach.recommendedWeeks(r, a) }
                let t = Int(RunningCalc.predictTime(distance: r.meters, vdot: a.vdot))
                h = t / 3600; m = t % 3600 / 60; s = t % 60
            }
        }

        Section {
            ReadinessSection(a: a)
            LabeledContent("Weekly average (4 wk)", value: fmt.distanceWithUnit(a.weeklyAvg4, decimals: 1))
            LabeledContent("Longest run (4 wk)", value: a.longest4 > 0 ? fmt.distanceWithUnit(a.longest4, decimals: 1) : "–")
            LabeledContent("Last run", value: a.daysSinceLastRun.map { $0 == 0 ? "Today" : $0 == 1 ? "Yesterday" : "\($0) days ago" } ?? "Never")
            LabeledContent("Current \(race.name) prediction", value: Coach.clock(predicted))
            if let pr { LabeledContent("Your \(race.name) best", value: Coach.clock(pr)) }
        } header: {
            Text("Your Current Fitness")
        } footer: {
            Text("VDOT \(String(format: "%.1f", a.vdot)) · \(a.vdotSource). The plan starts from today's readiness and keeps adapting: hard days move when you're fatigued or poorly recovered.")
        }

        Section {
            Stepper(value: $weeks, in: 4...24, onEditingChanged: { _ in weeksTouched = true }) {
                HStack {
                    Text("\(weeks) weeks")
                    if weeks == recommended { Text("Recommended").font(.caption.weight(.semibold)).foregroundStyle(.green) }
                }
            }
            DatePicker("Start", selection: $startDate, in: cal.startOfDay(for: Date())..., displayedComponents: .date)
            if let raceDate { LabeledContent("Race day", value: raceDate.formatted(date: .complete, time: .omitted)) }
        } header: {
            Text("Plan Length")
        } footer: {
            Text("Recommended: \(recommended) weeks for your current volume and the \(race.name).")
        }

        Section("Schedule") {
            Stepper("\(runsPerWeek) runs per week", value: $runsPerWeek, in: 3...6)
            Picker("Long run day", selection: $longDay) {
                ForEach(1...7, id: \.self) { Text(cal.weekdaySymbols[$0 - 1]).tag($0) }
            }
        }

        Section("Goal") {
            Picker("Goal", selection: $goalKind) {
                ForEach(PlanGoalKind.allCases) { k in
                    VStack(alignment: .leading) {
                        Text(k.name)
                        Text(k.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(k)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if goalKind == .custom { TimeWheels(h: $h, m: $m, s: $s) }
            if let target {
                LabeledContent("Target", value: "\(Coach.clock(target)) · \(fmt.pace(race.meters / target)) /\(fmt.distLabel)")
                let f = Coach.feasibility(race, time: target, weeks: weeks, a: a)
                VStack(alignment: .leading, spacing: 4) {
                    Text(f.label).font(.headline).foregroundStyle(f.color)
                    Text(f.message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }

        CreateButton(title: "Create Plan") {
            let request = Coach.PlanRequest(race: race, weeks: weeks, runsPerWeek: runsPerWeek, longRunWeekday: longDay,
                                            startDate: startDate, goalKind: goalKind, customTime: target)
            commit(Coach.generate(request, a: a, targetTime: target))
        }
    }
}

// MARK: PR attempt

private struct AttemptSections: View {
    let commit: (TrainingPlan) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var race = RaceDistance.attemptDistances[1]
    @State private var goalKind: PlanGoalKind = .pr
    @State private var pickDate = false
    @State private var date = Calendar.current.date(byAdding: .day, value: 3, to: Date())!
    @State private var h = 0
    @State private var m = 25
    @State private var s = 0

    var body: some View {
        let a = Coach.assess(model)
        let pr = race.effortID.flatMap { model.insights.bestEfforts[$0]?.first?.value }
        let custom = Double(h * 3600 + m * 60 + s)
        let preview = Coach.planAttempt(race: race, goalKind: goalKind, custom: custom, on: pickDate ? date : nil,
                                        autoTiming: !pickDate, a: a, model: model)
        let cal = Calendar.current

        Section {
            Picker("Distance", selection: $race) {
                ForEach(RaceDistance.attemptDistances) { Text($0.name == "Half Marathon" ? "Half" : $0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: race, initial: true) { _, r in
                let best = r.effortID.flatMap { model.insights.bestEfforts[$0]?.first?.value }
                let t = Int(best ?? RunningCalc.predictTime(distance: r.meters, vdot: a.vdot))
                h = t / 3600; m = t % 3600 / 60; s = t % 60
            }
        } header: {
            Text("Distance")
        } footer: {
            Text("A short block that times your attempt to your form: the coach decides how many easy, normal and sharpening days you need first.")
        }

        Section("Today") {
            ReadinessSection(a: a)
            if let pr { LabeledContent("Your \(race.name) best", value: Coach.clock(pr)) }
            LabeledContent("Current prediction", value: Coach.clock(RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)))
        }

        Section("Goal") {
            Picker("Goal", selection: $goalKind) {
                ForEach([PlanGoalKind.pr, .current, .custom]) { k in
                    Text(k == .current ? "Race My Fitness" : k.name).tag(k)
                }
            }
            .pickerStyle(.segmented)
            if goalKind == .custom { TimeWheels(h: $h, m: $m, s: $s) }
            if let t = preview.plan.goal.targetTime {
                LabeledContent("Target", value: "\(Coach.clock(t)) · \(fmt.pace(race.meters / t)) /\(fmt.distLabel)")
            }
            if let f = preview.feasibility {
                VStack(alignment: .leading, spacing: 4) {
                    Text(f.label).font(.headline).foregroundStyle(f.color)
                    Text(f.message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }

        Section {
            Picker("When", selection: $pickDate) {
                Text("When I'm Ready").tag(false)
                Text("On a Date").tag(true)
            }
            .pickerStyle(.segmented)
            if pickDate {
                DatePicker("Attempt day", selection: $date, in: cal.startOfDay(for: Date())...(cal.date(byAdding: .day, value: 21, to: Date())!),
                           displayedComponents: .date)
            } else {
                LabeledContent("Best day", value: preview.attemptDate.formatted(.dateTime.weekday(.wide).month().day()))
            }
        } header: {
            Text("Timing")
        } footer: {
            Text(pickDate ? "The days before are planned to get you as fresh as possible by then."
                          : "Re-checked every day: if you recover faster or slower than expected, the attempt moves with you.")
        }

        Section("Your Run-Up") {
            FormProjectionChart(points: preview.projected, target: preview.targetForm)
                .frame(height: 140)
                .padding(.vertical, 4)
            ForEach(preview.plan.allWorkouts) { w in
                HStack(spacing: 12) {
                    Text(w.date.formatted(.dateTime.weekday(.abbreviated).day()))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                    WorkoutKindBadge(kind: w.kind, size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(w.title).font(.subheadline.weight(.semibold))
                        if w.kind != .rest { Text(fmt.workoutSummary(w)).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(preview.explanation, id: \.self) { line in
                Label(line, systemImage: line.hasPrefix("⚠︎") ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(line.hasPrefix("⚠︎") ? Color.orange : Color.secondary)
            }
        }

        CreateButton(title: "Start \(goalKind == .pr ? "PR Attempt" : "Time Trial") Plan") { commit(preview.plan) }
    }
}

/// Projected form over the run-up, with the freshness target for the distance.
struct FormProjectionChart: View {
    let points: [(date: Date, form: Double)]
    let target: Double

    var body: some View {
        Chart {
            RuleMark(y: .value("Target", target))
                .foregroundStyle(.green.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Fresh enough").font(.caption2).foregroundStyle(.green)
                }
            ForEach(points, id: \.date) { p in
                LineMark(x: .value("Day", p.date, unit: .day), y: .value("Form", p.form))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.brand)
                PointMark(x: .value("Day", p.date, unit: .day), y: .value("Form", p.form))
                    .foregroundStyle(p.date == points.last?.date ? Color.yellow : Color.brand)
                    .symbolSize(p.date == points.last?.date ? 80 : 30)
            }
        }
        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
        .chartYAxisLabel("Form")
        .accessibilityLabel("Projected form reaches \(Coach.signed(points.last?.form ?? 0)) on attempt day; target \(Coach.signed(target)).")
    }
}

// MARK: Cycling

private struct CyclingSections: View {
    let commit: (TrainingPlan) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var weeks = 8
    @State private var rides = 4
    @State private var longDay = 7
    @State private var startDate = Date()
    @State private var ftp = 200.0
    @State private var testFirst = true

    var body: some View {
        let known = model.ftp
        let hours = Coach.recentRideHours(model)
        let cal = Calendar.current
        let effectiveFTP = known ?? ftp

        Section {
            if let known {
                LabeledContent("Current FTP", value: "\(Int(known)) W\(model.user.ftp == nil ? " (estimated)" : "")")
            } else {
                Stepper("FTP guess: \(Int(ftp)) W", value: $ftp, in: 80...450, step: 5)
            }
            LabeledContent("Recent riding", value: hours > 0 ? String(format: "%.1f h / week", hours) : "None in 4 weeks")
            LabeledContent("Target FTP", value: "\(Int((effectiveFTP * (1 + min(0.08, 0.01 * Double(weeks)))).rounded())) W")
        } header: {
            Text("FTP Builder")
        } footer: {
            Text("Endurance base, then sweet spot, then threshold and VO₂max work, with a recovery week every fourth week and an FTP test at the end. Workouts carry power targets and can go straight to your Apple Watch.")
        }

        Section("Schedule") {
            Stepper("\(weeks) weeks", value: $weeks, in: 4...12)
            Stepper("\(rides) rides per week", value: $rides, in: 3...5)
            Picker("Long ride day", selection: $longDay) {
                ForEach(1...7, id: \.self) { Text(cal.weekdaySymbols[$0 - 1]).tag($0) }
            }
            DatePicker("Start", selection: $startDate, in: cal.startOfDay(for: Date())..., displayedComponents: .date)
            Toggle("Start with an FTP test", isOn: Binding(get: { known == nil || testFirst }, set: { testFirst = $0 }))
                .disabled(known == nil)
        }

        CreateButton(title: "Create FTP Builder") {
            let r = Coach.RideRequest(weeks: weeks, ridesPerWeek: rides, longRideWeekday: longDay, startDate: startDate,
                                      ftp: effectiveFTP, testFirst: known == nil || testFirst)
            commit(Coach.generateCycling(r, model: model))
        }
    }
}

// MARK: Plan view

struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var selectedWeek: Int?
    @State private var confirmEnd = false
    @State private var showBuilder = false
    @State private var watchMessage: String?

    var body: some View {
        if let plan = model.user.plan {
            let current = plan.week(containing: Date())?.index ?? (Date() < plan.startDate ? 0 : plan.weeks.count - 1)
            let weekIndex = selectedWeek ?? current
            let week = plan.weeks[min(weekIndex, plan.weeks.count - 1)]
            ScrollView {
                VStack(spacing: 16) {
                    header(plan, current: current)
                    if plan.planKind == .attempt { attemptWhy(plan) }
                    if plan.planKind != .attempt { phaseTimeline(plan, current: current) }
                    if plan.weeks.count > 1 { weekPicker(plan, selected: weekIndex, current: current) }
                    weekCard(week, plan: plan)
                    toolsCard(plan)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle(plan.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("New Plan", systemImage: "plus") { showBuilder = true }
                        Button("End Plan", systemImage: "xmark.circle", role: .destructive) { confirmEnd = true }
                    } label: { Label("More", systemImage: "ellipsis") }
                }
            }
            .confirmationDialog("End this plan?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End Plan", role: .destructive) { model.user.plan = nil }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your completed workouts stay in your history.")
            }
            .sheet(isPresented: $showBuilder) { PlanBuilderView() }
        } else {
            ContentUnavailableView("No Active Plan", systemImage: "calendar.badge.plus", description: Text("Create a plan from the Training tab."))
        }
    }

    private func header(_ plan: TrainingPlan, current: Int) -> some View {
        let adherence = Coach.adherence(plan, model: model)
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: plan.raceDate).day ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.raceDate.formatted(date: .complete, time: .omitted)).font(.footnote).foregroundStyle(.secondary)
                    switch plan.planKind {
                    case .cycling:
                        Text(plan.targetFTP.map { "FTP to \(Int($0)) W" } ?? "Raise your FTP").font(.title2.weight(.bold))
                        if let s = plan.startFTP { Text("From \(Int(s)) W").font(.subheadline).foregroundStyle(Color.brand) }
                    default:
                        Text(plan.goal.targetTime.map { "\(plan.goal.distanceName) in \(Coach.clock($0))" } ?? "Finish the \(plan.goal.distanceName)")
                            .font(.title2.weight(.bold))
                        if let t = plan.goal.targetTime {
                            Text("Goal pace \(fmt.pace(plan.goal.distance / t)) /\(fmt.distLabel)").font(.subheadline).foregroundStyle(Color.brand)
                        }
                    }
                }
                Spacer()
                if adherence.due > 0 {
                    VStack(spacing: 2) {
                        GoalRing(progress: Double(adherence.done) / Double(adherence.due), size: 56, lineWidth: 6, color: .green)
                        Text("Completed").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            StatRow {
                switch plan.planKind {
                case .attempt:
                    StatTile(label: "Attempt In", value: "\(max(0, days))", unit: days == 1 ? "day" : "days")
                    StatTile(label: "Prep Days", value: "\(plan.allWorkouts.count - 1)")
                    StatTile(label: "Timing", value: plan.autoTiming == true ? "Auto" : "Fixed")
                case .cycling:
                    StatTile(label: "Week", value: "\(min(current + 1, plan.weeks.count))", unit: "of \(plan.weeks.count)")
                    StatTile(label: "FTP", value: "\(Int(plan.startFTP ?? 0))→\(Int(plan.targetFTP ?? 0))", unit: "W")
                    StatTile(label: "Peak Week", value: String(format: "%.1f", plan.peakWeekly / 3600), unit: "h")
                case .race:
                    StatTile(label: "Week", value: "\(min(current + 1, plan.weeks.count))", unit: "of \(plan.weeks.count)")
                    StatTile(label: "Race In", value: "\(max(0, days))", unit: days == 1 ? "day" : "days")
                    StatTile(label: "VDOT", value: String(format: "%.0f→%.0f", plan.startVDOT, plan.targetVDOT))
                    StatTile(label: "Peak Week", value: fmt.distance(plan.peakWeekly, decimals: 0), unit: fmt.distLabel)
                }
            }
        }
        .card()
    }

    @ViewBuilder
    private func attemptWhy(_ plan: TrainingPlan) -> some View {
        if let race = RaceDistance.all.first(where: { abs($0.meters - plan.goal.distance) < 1 }), plan.raceDate >= Calendar.current.startOfDay(for: Date()) {
            let preview = Coach.planAttempt(race: race, goalKind: plan.goal.kind, custom: plan.goal.targetTime, on: plan.raceDate,
                                            autoTiming: plan.autoTiming ?? false, a: Coach.assess(model), model: model)
            VStack(alignment: .leading, spacing: 10) {
                CardHeader("Projected Form", subtitle: "Fitness minus fatigue, day by day")
                FormProjectionChart(points: preview.projected, target: preview.targetForm).frame(height: 140)
                ForEach(preview.explanation, id: \.self) { line in
                    Label(line, systemImage: line.hasPrefix("⚠︎") ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .font(.footnote).foregroundStyle(line.hasPrefix("⚠︎") ? Color.orange : Color.secondary)
                }
            }
            .card()
        }
    }

    private func phaseTimeline(_ plan: TrainingPlan, current: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 2) {
                ForEach(plan.weeks) { w in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(w.phase.color.opacity(w.index == current ? 1 : 0.45))
                        .frame(height: w.index == current ? 14 : 10)
                }
            }
            .frame(height: 14)
            HStack(spacing: 12) {
                ForEach([PlanPhase.base, .build, .peak, .taper, .race], id: \.self) { p in
                    if plan.weeks.contains(where: { $0.phase == p }) {
                        HStack(spacing: 4) {
                            Circle().fill(p.color).frame(width: 7, height: 7)
                            Text(p.name).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plan phases, currently week \(current + 1)")
    }

    private func weekPicker(_ plan: TrainingPlan, selected: Int, current: Int) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(plan.weeks) { w in
                        Button { selectedWeek = w.index } label: {
                            VStack(spacing: 2) {
                                Text("W\(w.index + 1)").font(.subheadline.weight(.bold))
                                let v = fmt.planVolume(w.targetDistance, plan: plan)
                                Text(v.0 + (plan.planKind == .cycling ? "h" : "")).font(.caption2).monospacedDigit()
                            }
                            .frame(width: 52, height: 48)
                            .foregroundStyle(w.index == selected ? Color.onBrand : (w.index == current ? Color.brand : .primary))
                            .background(w.index == selected ? AnyShapeStyle(Color.brand) : AnyShapeStyle(Color.cardBackground),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.pressable)
                        .id(w.index)
                        .accessibilityLabel("Week \(w.index + 1)")
                        .accessibilityAddTraits(w.index == selected ? .isSelected : [])
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
            .onAppear { proxy.scrollTo(current, anchor: .center) }
        }
    }

    private func weekCard(_ w: PlanWeek, plan: TrainingPlan) -> some View {
        let done = w.workouts.compactMap { Coach.completedRun(for: $0, model: model) }
        let actual = plan.planKind == .cycling ? done.reduce(0) { $0 + $1.movingTime } : done.reduce(0) { $0 + $1.distance }
        let a = fmt.planVolume(actual, plan: plan), t = fmt.planVolume(w.targetDistance, plan: plan)
        let first = w.workouts.first?.date ?? w.start
        let end = w.workouts.last?.date ?? w.start
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(plan.planKind == .attempt ? "Run-Up" : "Week \(w.index + 1)").font(.headline)
                        if plan.planKind != .attempt { Text(w.phase.name).font(.caption.weight(.bold)).foregroundStyle(w.phase.color) }
                        if w.isCutback { Text("Recovery Week").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    }
                    Text(first.formatted(.dateTime.month().day()) + " – " + end.formatted(.dateTime.month().day()))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(a.0) / \(t.0) \(t.1)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text("done / planned").font(.caption2).foregroundStyle(.secondary)
                }
            }
            ProgressView(value: min(1, actual / max(1, w.targetDistance))).tint(.green)
            if plan.planKind != .attempt { Text(w.phase.focus).font(.footnote).foregroundStyle(.secondary) }
            Divider()
            ForEach(w.workouts) { PlanDayRow(workout: $0) }
        }
        .card()
    }

    private func toolsCard(_ plan: TrainingPlan) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader("Tools")
            if WatchWorkouts.isSupported {
                Button {
                    watchMessage = "Sending…"
                    Task {
                        do {
                            let n = try await WatchWorkouts.syncUpcoming(plan)
                            watchMessage = "Sent \(n) workout\(n == 1 ? "" : "s") to the Workout app on your Apple Watch."
                        } catch { watchMessage = error.localizedDescription }
                    }
                } label: {
                    Label("Send Next 7 Days to Apple Watch", systemImage: "applewatch").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Toggle("Keep Apple Watch in sync", isOn: $model.user.watchAutoSync)
                    .font(.subheadline)
                if let watchMessage { Text(watchMessage).font(.caption).foregroundStyle(.secondary) }
            }
            if plan.planKind != .cycling {
                NavigationLink(value: Route.racePacing) {
                    Label("Race-Day Pacing Plan", systemImage: "flag.checkered").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .card()
    }
}
