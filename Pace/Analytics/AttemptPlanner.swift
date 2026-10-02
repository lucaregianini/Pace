import Foundation

/// A short block that times a PR attempt (or time trial) to your current form: the coach projects how fresh
/// you'll be each day and picks the fewest preparation days that get you there.
struct AttemptPreview {
    var plan: TrainingPlan
    var prepDays: Int
    var attemptDate: Date
    /// Projected form (fitness − fatigue) on the morning of each day, including the attempt.
    var projected: [(date: Date, form: Double)]
    var attemptForm: Double
    var targetForm: Double
    var explanation: [String]
    var feasibility: Coach.Feasibility?
    /// When a date was chosen and another nearby day projects clearly better.
    var betterDate: Date?
}

extension Coach {
    static func attemptFormTarget(_ race: RaceDistance) -> Double {
        switch race.id {
        case "mile": 3
        case "5k": 5
        case "10k": 8
        default: 12
        }
    }

    static func minPrepDays(_ race: RaceDistance, _ a: RunnerAssessment) -> Int {
        var n = race.meters > 15000 ? 3 : race.meters > 6000 ? 2 : 1
        switch a.status {
        case .veryTired: n = max(n, 3)
        case .tired: n = max(n, 2)
        case .detrained, .newRunner: n = max(n, 5)
        default: break
        }
        return n
    }

    static func attemptTarget(_ race: RaceDistance, kind: PlanGoalKind, custom: Double?, a: RunnerAssessment, pr: Double?) -> Double? {
        let predicted = RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)
        switch kind {
        case .finish: return nil
        case .current: return predicted
        case .pr: return ((pr ?? predicted) * 0.995).rounded()
        case .custom: return custom
        }
    }

    static func attemptFeasibility(_ race: RaceDistance, time: Double, a: RunnerAssessment) -> Feasibility {
        let predicted = RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)
        let gap = time / predicted - 1
        let req = RunningCalc.vdot(distance: race.meters, time: time)
        if gap >= 0 {
            return .init(label: "On Track", color: .green, message: "Your current fitness predicts \(clock(predicted)). Arrive fresh and it's there.", requiredVDOT: req)
        }
        if gap >= -0.015 {
            return .init(label: "Possible", color: .green, message: "Needs a great day: current fitness predicts \(clock(predicted)).", requiredVDOT: req)
        }
        if gap >= -0.04 {
            return .init(label: "A Stretch", color: .orange, message: "Current fitness predicts \(clock(predicted)). It'll take everything — pace the first half carefully.", requiredVDOT: req)
        }
        return .init(label: "Unlikely Right Now", color: .red, message: "Current fitness predicts \(clock(predicted)). A full training plan would get you there.", requiredVDOT: req)
    }

    /// Load per hour of easy running, learned from your history.
    @MainActor
    static func easyLoadPerHour(_ model: AppModel) -> Double {
        let cutoff = Date().addingTimeInterval(-120 * 86400)
        let rates = model.activities.filter { $0.sport == .run && $0.start > cutoff && $0.movingTime > 900 }
            .compactMap { a in model.insights.effort[a.id].map { $0 / (a.movingTime / 3600) } }
        return SeriesMath.percentile(rates, 0.3) ?? 55
    }

    static func loadFactor(_ k: WorkoutKind) -> Double {
        switch k {
        case .rest: 0
        case .recovery: 0.75
        case .easy: 1
        case .strides: 1.1
        case .steady: 1.35
        case .racePace: 1.7
        default: 1.2
        }
    }

    /// Kinds for the days before the attempt.
    static func attemptTemplate(_ n: Int, race: RaceDistance, a: RunnerAssessment) -> [WorkoutKind] {
        guard n > 0 else { return [] }
        var k = [WorkoutKind](repeating: .easy, count: n)
        let fatigued = a.isFatigued
        let needsSharpen = (a.daysSinceQuality ?? 99) > 7 || a.status == .detrained
        // Middle days alternate easy and a normal "steady" run ("easy, normal, easy, attempt").
        if !fatigued && n >= 3 {
            for i in stride(from: 1, to: n - 1, by: 2) { k[i] = .steady }
        }
        if needsSharpen && n >= 4 { k[n - 3] = .racePace }
        if n >= 5 { k[n - 2] = .rest }
        k[n - 1] = race.meters > 15000 ? .rest : .strides
        if n == 1 { k[0] = race.meters > 15000 ? .rest : .easy }
        if a.status == .veryTired { k[0] = .rest; if n >= 4 { k[1] = .recovery } }
        else if a.status == .tired { k[0] = .recovery }
        return k
    }

    @MainActor
    static func planAttempt(race: RaceDistance, goalKind: PlanGoalKind, custom: Double?, on fixed: Date?, autoTiming: Bool,
                            a: RunnerAssessment, model: AppModel, now: Date = Date()) -> AttemptPreview {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let ranToday = model.activities.contains { $0.sport == .run && cal.isDateInToday($0.start) }
        let start = ranToday ? cal.date(byAdding: .day, value: 1, to: today)! : today
        let pr = race.effortID.flatMap { model.insights.bestEfforts[$0]?.first?.value }
        let target = attemptTarget(race, kind: goalKind, custom: custom, a: a, pr: pr)
        let goalSpeed = target.map { race.meters / $0 }
        let p = TrainingPaces(vdot: a.vdot)
        let easySpeed = (p.easy.0 + p.easy.1) / 2
        let rate = easyLoadPerHour(model)
        let threshold = attemptFormTarget(race)
        let minN = minPrepDays(race, a)

        // Fitness and fatigue at the start of `start`.
        let series = model.insights.fitness
        let base = ranToday ? series.last : (series.count >= 2 ? series[series.count - 2] : series.last)
        let fit0 = base?.fitness ?? 0, fat0 = base?.fatigue ?? 0
        let kFit = 1 - exp(-1.0 / 42), kFat = 1 - exp(-1.0 / 7)

        let easyD = min(10000, max(3000, a.typicalRun * 0.8))
        func distance(_ k: WorkoutKind) -> Double {
            switch k {
            case .rest: 0
            case .recovery: max(3000, easyD * 0.7)
            case .strides: max(3500, easyD * 0.7)
            case .steady: max(4000, a.typicalRun)
            case .racePace: race.meters > 15000 ? 9000 : 6000
            default: easyD
            }
        }
        func simulate(_ kinds: [WorkoutKind]) -> [(Date, Double)] {
            var fit = fit0, fat = fat0
            var out: [(Date, Double)] = []
            for (i, k) in kinds.enumerated() {
                out.append((cal.date(byAdding: .day, value: i, to: start)!, fit - fat))
                let load = distance(k) / easySpeed / 3600 * rate * loadFactor(k)
                fit += (load - fit) * kFit
                fat += (load - fat) * kFat
            }
            out.append((cal.date(byAdding: .day, value: kinds.count, to: start)!, fit - fat))
            return out
        }
        func formAt(_ n: Int) -> Double { simulate(attemptTemplate(n, race: race, a: a)).last?.1 ?? 0 }

        // Best n: fewest days reaching the target form, else the freshest within two weeks.
        let range = minN...14
        let asap = range.first { formAt($0) >= threshold } ?? range.max { formAt($0) < formAt($1) - 0.5 } ?? minN
        var n = asap
        var betterDate: Date?
        if let fixed {
            n = max(0, cal.dateComponents([.day], from: start, to: cal.startOfDay(for: fixed)).day ?? asap)
            if formAt(n) < threshold - 1.5, n != asap, abs(formAt(asap) - formAt(n)) > 2 {
                betterDate = cal.date(byAdding: .day, value: asap, to: start)
            }
        }
        let kinds = attemptTemplate(n, race: race, a: a)
        let projected = simulate(kinds)
        let attemptDate = cal.date(byAdding: .day, value: n, to: start)!

        // Workouts
        var workouts: [PlannedWorkout] = []
        for (i, k) in kinds.enumerated() {
            let date = cal.date(byAdding: .day, value: i, to: start)!
            var w = build(k, distance: distance(k), paces: p, goalSpeed: goalSpeed, date: date)
            if k == .racePace { w.title = "Tune-Up at Goal Pace"; w.purpose = "Short reps at goal pace to wake the legs up without tiring them." }
            if k == .strides && i == kinds.count - 1 { w.title = "Shakeout + Strides"; w.purpose = "Short and relaxed. A few strides to feel sharp for tomorrow." }
            workouts.append(w)
        }
        var attempt = build(.race, distance: race.meters, paces: p, goalSpeed: goalSpeed, date: attemptDate)
        attempt.title = "\(race.name) \(goalKind == .pr ? "PR Attempt" : "Time Trial")"
        attempt.steps.insert(step(.warmup, "Strides", duration: 20, repeats: 4, pace: p.repetition, recovery: "Walk back", zone: 4, recoverySeconds: 60), at: 1)
        attempt.steps.append(step(.cooldown, "Cool-down", distance: 1500, pace: p.recovery, zone: 1))
        if let target {
            attempt.purpose = "Goal \(clock(target)) (\(clock(target / race.meters * 1000)) per km). Run the first kilometre controlled, settle, and empty the tank over the last third."
        } else {
            attempt.purpose = "Run it as a time trial: controlled start, steady middle, strong finish."
        }
        workouts.append(attempt)

        // Explanation
        var why: [String] = []
        let form0 = a.form ?? projected.first?.1 ?? 0
        let lastHard = a.daysSinceQuality.map { $0 == 0 ? "today" : $0 == 1 ? "yesterday" : "\($0) days ago" } ?? "a while ago"
        switch a.status {
        case .fresh, .ready:
            why.append("You're \(form0 >= 10 ? "fresh" : "in balance") (form \(signed(form0))) and your last hard session was \(lastHard).")
            if a.status == .ready, let note = a.recoveryNote { why.append(note) }
        case .tired, .veryTired:
            why.append(a.recoveryNote ?? "You're carrying fatigue (form \(signed(form0))), so the first days are for recovery.")
        case .detrained, .newRunner:
            why.append("You haven't trained much lately, so a few runs come first to wake the legs up — easy, a normal run, easy — before the attempt.")
        }
        let prepWord = n == 0 ? "today" : n == 1 ? "after one day of preparation" : "after \(n) days of preparation"
        why.append("Projected form on attempt day: \(signed(projected.last?.1 ?? 0)) (target \(signed(threshold)) for a \(race.name)) — \(prepWord).")
        if kinds.contains(.racePace) { why.append("No hard running in over a week, so there's one short tune-up at goal pace three days out.") }
        if let betterDate { why.append("⚠︎ You'd be fresher on \(betterDate.formatted(.dateTime.weekday(.wide).month().day())) (form \(signed(formAt(asap))) vs \(signed(formAt(n)))).") }
        if fixed != nil, n < minN { why.append("⚠︎ That's less preparation than recommended for your current state.") }

        // Plan in 7-day chunks from the first day.
        var weeks: [PlanWeek] = []
        for (i, chunk) in stride(from: 0, to: workouts.count, by: 7).map({ Array(workouts[$0..<min($0 + 7, workouts.count)]) }).enumerated() {
            let isLast = (i + 1) * 7 >= workouts.count
            weeks.append(PlanWeek(index: i, phase: isLast ? .race : .taper, start: chunk[0].date,
                                  targetDistance: chunk.reduce(0) { $0 + $1.distance }, isCutback: false, workouts: chunk))
        }
        let targetVDOT = target.map { RunningCalc.vdot(distance: race.meters, time: $0) } ?? a.vdot
        var plan = TrainingPlan(goal: PlanGoal(distance: race.meters, distanceName: race.name, kind: goalKind, targetTime: target),
                                createdAt: Date(), startDate: start, raceDate: attemptDate,
                                runsPerWeek: workouts.filter { $0.kind != .rest }.count,
                                longRunWeekday: cal.component(.weekday, from: attemptDate),
                                startVDOT: a.vdot, targetVDOT: targetVDOT, startWeekly: a.weeklyAvg4,
                                peakWeekly: weeks.map(\.targetDistance).max() ?? 0, weeks: weeks)
        plan.kind = .attempt
        plan.autoTiming = autoTiming

        return AttemptPreview(plan: plan, prepDays: n, attemptDate: attemptDate, projected: projected,
                              attemptForm: projected.last?.1 ?? 0, targetForm: threshold, explanation: why,
                              feasibility: target.map { attemptFeasibility(race, time: $0, a: a) }, betterDate: betterDate)
    }

    /// Keeps an auto-timed attempt aligned with your form. The date only moves when the current one no longer looks good.
    @MainActor
    static func retimeAttempt(_ plan: TrainingPlan, a: RunnerAssessment, model: AppModel, now: Date = Date()) -> TrainingPlan {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        guard plan.raceDate > today, let race = RaceDistance.all.first(where: { abs($0.meters - plan.goal.distance) < 1 }) else { return plan }
        let custom = plan.goal.kind == .custom ? plan.goal.targetTime : nil
        let keep = planAttempt(race: race, goalKind: plan.goal.kind, custom: custom ?? plan.goal.targetTime, on: plan.raceDate,
                               autoTiming: true, a: a, model: model, now: now)
        let chosen = keep.attemptForm >= keep.targetForm - 1.5 ? keep
            : planAttempt(race: race, goalKind: plan.goal.kind, custom: custom ?? plan.goal.targetTime, on: nil,
                          autoTiming: true, a: a, model: model, now: now)
        // Keep the days already behind you; replace the rest.
        let past = plan.allWorkouts.filter { $0.date < chosen.plan.startDate }
        let future = chosen.plan.allWorkouts
        let oldFuture = plan.allWorkouts.filter { $0.date >= chosen.plan.startDate }
        if oldFuture.map(\.kind) == future.map(\.kind), cal.isDate(plan.raceDate, inSameDayAs: chosen.attemptDate) { return plan }
        let all = past + future
        var weeks: [PlanWeek] = []
        for (i, chunk) in stride(from: 0, to: all.count, by: 7).map({ Array(all[$0..<min($0 + 7, all.count)]) }).enumerated() {
            weeks.append(PlanWeek(index: i, phase: (i + 1) * 7 >= all.count ? .race : .taper, start: chunk[0].date,
                                  targetDistance: chunk.reduce(0) { $0 + $1.distance }, isCutback: false, workouts: chunk))
        }
        var p = plan
        p.weeks = weeks
        p.raceDate = chosen.attemptDate
        p.goal.targetTime = chosen.plan.goal.targetTime ?? plan.goal.targetTime
        if !cal.isDate(plan.raceDate, inSameDayAs: chosen.attemptDate), var last = p.weeks.last?.workouts.last {
            last.note = "Re-timed from \(plan.raceDate.formatted(.dateTime.weekday(.wide))) to match your form."
            p.weeks[p.weeks.count - 1].workouts[p.weeks[p.weeks.count - 1].workouts.count - 1] = last
        }
        return p
    }

    static func signed(_ x: Double) -> String { x >= 0 ? "+\(Int(x.rounded()))" : "\(Int(x.rounded()))" }
}
