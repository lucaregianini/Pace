import SwiftUI

// MARK: Training tab card

struct PlanSummaryCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var showBuilder = false

    var body: some View {
        Group {
            if let plan = model.user.plan, !plan.isFinished {
                active(plan)
            } else {
                empty
            }
        }
        .sheet(isPresented: $showBuilder) { PlanBuilderView() }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                WorkoutKindBadge(kind: .race, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Training Plans").font(.headline)
                    Text("5K · 10K · Half · Marathon").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Text("A plan built from your own data: current fitness, recent volume and fatigue. Every workout has target paces, and it adapts to how you're recovering.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { showBuilder = true } label: {
                Label("Create a Plan", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
        }
        .card()
    }

    private func active(_ plan: TrainingPlan) -> some View {
        let week = plan.week(containing: Date()) ?? plan.weeks.first!
        let adherence = Coach.adherence(plan, model: model)
        let daysToRace = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: plan.raceDate).day ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            NavigationLink { PlanView() } label: {
                HStack(spacing: 12) {
                    WorkoutKindBadge(kind: .race, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(plan.goal.distanceName) Plan").font(.headline)
                        Text("Week \(week.index + 1) of \(plan.weeks.count) · \(week.phase.name) · \(daysToRace > 0 ? "\(daysToRace) days to race" : "Race week")")
                            .font(.footnote).foregroundStyle(.secondary)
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
        NavigationLink { PlannedWorkoutView(workout: workout) } label: {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(workout.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(.semibold))
                    Text(workout.date.formatted(.dateTime.day())).font(.subheadline.weight(.bold)).monospacedDigit()
                }
                .foregroundStyle(isToday ? Color.brand : .secondary)
                .frame(width: 36)
                WorkoutKindBadge(kind: workout.kind, size: compact ? 28 : 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(workout.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if workout.kind != .rest {
                        Text([fmt.distanceWithUnit(workout.distance, decimals: 1), compact ? nil : fmt.paceRange(workout.fast, workout.slow)]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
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
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @State private var race = RaceDistance.all[0]
    @State private var weeks = 8
    @State private var weeksTouched = false
    @State private var runsPerWeek = 4
    @State private var longDay = 1
    @State private var startDate = Date()
    @State private var goalKind: PlanGoalKind = .current
    @State private var h = 0
    @State private var m = 25
    @State private var s = 0
    @State private var confirmReplace = false

    var body: some View {
        let a = Coach.assess(model)
        let pr = race.effortID.flatMap { model.insights.bestEfforts[$0]?.first?.value }
        let recommended = Coach.recommendedWeeks(race, a)
        let target = Coach.targetTime(race, kind: goalKind, custom: Double(h * 3600 + m * 60 + s), a: a, pr: pr)
        let predicted = RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)
        let cal = Calendar.current
        let firstWeek = Coach.planWeekStart(for: startDate, longRunWeekday: longDay)
        let raceDate = cal.date(byAdding: .day, value: 7 * weeks - 1, to: firstWeek)

        NavigationStack {
            Form {
                Section("Race Distance") {
                    Picker("Distance", selection: $race) {
                        ForEach(RaceDistance.all) { Text($0.name == "Half Marathon" ? "Half" : $0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: race, initial: true) { _, r in
                        if !weeksTouched { weeks = Coach.recommendedWeeks(r, a) }
                        let t = Int(RunningCalc.predictTime(distance: r.meters, vdot: a.vdot))
                        h = t / 3600; m = t % 3600 / 60; s = t % 60
                    }
                }

                Section {
                    HStack(spacing: 10) {
                        Image(systemName: a.symbol).foregroundStyle(a.color)
                        Text(a.title).font(.headline)
                    }
                    Text(a.message).font(.footnote).foregroundStyle(.secondary)
                    LabeledContent("Weekly average (4 wk)", value: fmt.distanceWithUnit(a.weeklyAvg4, decimals: 1))
                    LabeledContent("Longest run (4 wk)", value: a.longest4 > 0 ? fmt.distanceWithUnit(a.longest4, decimals: 1) : "–")
                    LabeledContent("Last run", value: a.daysSinceLastRun.map { $0 == 0 ? "Today" : "\($0) days ago" } ?? "Never")
                    LabeledContent("Current \(race.name) prediction", value: Coach.clock(predicted))
                    if let pr { LabeledContent("Your \(race.name) best", value: Coach.clock(pr)) }
                } header: {
                    Text("Your Current Fitness")
                } footer: {
                    Text("VDOT \(String(format: "%.1f", a.vdot)) · \(a.vdotSource).")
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

                Section {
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
                    if goalKind == .custom {
                        HStack(spacing: 0) {
                            wheel("h", $h, 0...6)
                            wheel("m", $m, 0...59)
                            wheel("s", $s, 0...59)
                        }
                        .frame(height: 120)
                    }
                    if let target {
                        LabeledContent("Target", value: "\(Coach.clock(target)) · \(fmt.pace(race.meters / target)) /\(fmt.distLabel)")
                        let f = Coach.feasibility(race, time: target, weeks: weeks, a: a)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.label).font(.headline).foregroundStyle(f.color)
                            Text(f.message).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Goal")
                }

                Section {
                    Button {
                        if model.user.plan != nil && !(model.user.plan?.isFinished ?? true) { confirmReplace = true } else { create(a, target) }
                    } label: {
                        Text("Create Plan").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("New Training Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Replace your current plan?", isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Replace Plan", role: .destructive) { create(a, target) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func wheel(_ unit: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        Picker(unit, selection: value) {
            ForEach(Array(range), id: \.self) { Text("\($0) \(unit)").tag($0) }
        }
        .pickerStyle(.wheel)
    }

    private func create(_ a: RunnerAssessment, _ target: Double?) {
        let request = Coach.PlanRequest(race: race, weeks: weeks, runsPerWeek: runsPerWeek, longRunWeekday: longDay,
                                        startDate: startDate, goalKind: goalKind, customTime: target)
        model.user.plan = Coach.generate(request, a: a, targetTime: target)
        dismiss()
    }
}

// MARK: Plan view

struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var selectedWeek: Int?
    @State private var confirmEnd = false
    @State private var showBuilder = false

    var body: some View {
        if let plan = model.user.plan {
            let current = plan.week(containing: Date())?.index ?? (Date() < plan.startDate ? 0 : plan.weeks.count - 1)
            let weekIndex = selectedWeek ?? current
            let week = plan.weeks[min(weekIndex, plan.weeks.count - 1)]
            ScrollView {
                VStack(spacing: 16) {
                    header(plan, current: current)
                    phaseTimeline(plan, current: current)
                    weekPicker(plan, selected: weekIndex, current: current)
                    weekCard(week)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle("\(plan.goal.distanceName) Plan")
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
                Text("Your completed runs stay in your history.")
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
                    Text(plan.goal.targetTime.map { "\(plan.goal.distanceName) in \(Coach.clock($0))" } ?? "Finish the \(plan.goal.distanceName)")
                        .font(.title2.weight(.bold))
                    if let t = plan.goal.targetTime {
                        Text("Goal pace \(fmt.pace(plan.goal.distance / t)) /\(fmt.distLabel)").font(.subheadline).foregroundStyle(Color.brand)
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
                StatTile(label: "Week", value: "\(min(current + 1, plan.weeks.count))", unit: "of \(plan.weeks.count)")
                StatTile(label: "Race In", value: "\(max(0, days))", unit: "days")
                StatTile(label: "VDOT", value: String(format: "%.0f→%.0f", plan.startVDOT, plan.targetVDOT))
                StatTile(label: "Peak Week", value: fmt.distance(plan.peakWeekly, decimals: 0), unit: fmt.distLabel)
            }
        }
        .card()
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
                                Text(fmt.distance(w.targetDistance, decimals: 0)).font(.caption2).monospacedDigit()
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

    private func weekCard(_ w: PlanWeek) -> some View {
        let actual = w.workouts.compactMap { Coach.completedRun(for: $0, model: model) }.reduce(0) { $0 + $1.distance }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Week \(w.index + 1)").font(.headline)
                        Text(w.phase.name).font(.caption.weight(.bold)).foregroundStyle(w.phase.color)
                        if w.isCutback { Text("Recovery Week").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    }
                    Text(w.start.formatted(.dateTime.month().day()) + " – " + (Calendar.current.date(byAdding: .day, value: 6, to: w.start) ?? w.start).formatted(.dateTime.month().day()))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(fmt.distance(actual, decimals: 1)) / \(fmt.distance(w.targetDistance, decimals: 0)) \(fmt.distLabel)")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text("done / planned").font(.caption2).foregroundStyle(.secondary)
                }
            }
            ProgressView(value: min(1, actual / max(1, w.targetDistance))).tint(.green)
            Text(w.phase.focus).font(.footnote).foregroundStyle(.secondary)
            Divider()
            ForEach(w.workouts) { PlanDayRow(workout: $0) }
        }
        .card()
    }
}
