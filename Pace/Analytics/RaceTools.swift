import Foundation

// MARK: Race-day pacing

struct PacingSplit: Identifiable {
    let id: Int
    /// Meters in this split.
    let length: Double
    let time: Double
    let elapsed: Double
    let grade: Double
    let elevationChange: Double
    /// Seconds per unit distance (km or mile).
    let pace: Double
}

enum RacePacing {
    enum Strategy: String, CaseIterable, Identifiable {
        case even, negative
        var id: String { rawValue }
        var name: String { self == .even ? "Even Effort" : "Negative Split" }
        var detail: String {
            self == .even
                ? "Same effort throughout: slower uphill, faster downhill."
                : "Start about 1% conservative and bring it home faster."
        }
    }

    /// Splits for a target time. `course` (optional) supplies the elevation profile, stretched to the race distance.
    static func plan(distance D: Double, target T: Double, unit U: Double, strategy: Strategy, course: [RunSample]?) -> [PacingSplit] {
        guard D > 0, T > 0 else { return [] }
        let n = Int((D / U).rounded(.up))
        let profile = (course ?? []).filter { $0.alt != nil }
        let L = profile.last?.x ?? 0
        func alt(atRace x: Double) -> Double? {
            guard L > 0, profile.count > 1 else { return nil }
            let cx = x / D * L
            let i = profile.firstIndex { $0.x >= cx } ?? profile.count - 1
            return profile[i].alt
        }
        var parts: [(len: Double, grade: Double, elev: Double, weight: Double)] = []
        for i in 0..<n {
            let a = Double(i) * U, b = min(D, Double(i + 1) * U)
            let len = b - a
            let elev = (alt(atRace: b) ?? 0) - (alt(atRace: a) ?? 0)
            let grade = len > 0 ? elev / (len * (L > 0 ? L / D : 1)) : 0
            var w = len * RunningCalc.gapFactor(grade: grade)
            if strategy == .negative { w *= (a + len / 2) < D / 2 ? 1.01 : 0.99 }
            parts.append((len, grade, elev, w))
        }
        let total = parts.reduce(0) { $0 + $1.weight }
        var elapsed = 0.0
        return parts.enumerated().map { i, p in
            let t = T * p.weight / total
            elapsed += t
            return PacingSplit(id: i, length: p.len, time: t, elapsed: elapsed, grade: p.grade, elevationChange: p.elev, pace: t / p.len * U)
        }
    }
}

// MARK: Post-race report

struct RaceReport {
    var name: String
    var distance: Double
    var time: Double
    var goal: Double?
    var previousBest: Double?
    var vdot: Double
    var equivalents: [(String, Double)]
    var firstHalf: Double?
    var secondHalf: Double?
    var fastestSplit: (Int, Double)?
    var slowestSplit: (Int, Double)?
    var hrDrift: Double?
    var highlights: [String]

    var isPR: Bool { previousBest.map { time < $0 } ?? true }
}

extension Coach {
    /// The plan workout (race or attempt) on the activity's day, if any.
    @MainActor
    static func plannedRace(for a: ActivitySummary, model: AppModel) -> (PlannedWorkout, TrainingPlan)? {
        guard let plan = model.user.plan, let w = plan.workout(on: a.start), w.kind == .race else { return nil }
        return (w, plan)
    }

    @MainActor
    static func isRace(_ a: ActivitySummary, model: AppModel) -> Bool {
        guard a.sport == .run, a.hasDistance else { return false }
        return model.annotation(for: a.id).tag == .race || plannedRace(for: a, model: model) != nil
    }

    @MainActor
    static func raceReport(_ a: ActivitySummary, detail: ActivityDetail, model: AppModel, units: Double) -> RaceReport? {
        guard isRace(a, model: model) else { return nil }
        let race = RaceDistance.all.min { abs($0.meters - a.distance) < abs($1.meters - a.distance) }
        let matches = race.map { abs($0.meters - a.distance) / $0.meters < 0.06 } ?? false
        let D = matches ? race!.meters : a.distance
        let name = matches ? race!.name : "Race"
        let effortTime = matches ? race?.effortID.flatMap { model.analyses[a.id]?.bestEfforts[$0] } : nil
        let T = effortTime ?? a.movingTime
        let others = matches ? (race?.effortID.flatMap { model.insights.bestEfforts[$0] } ?? []) : []
        let previous = others.filter { $0.activityID != a.id && $0.date < a.start }.map(\.value).min()
        let goal = plannedRace(for: a, model: model)?.1.goal.targetTime
        let vdot = RunningCalc.vdot(distance: D, time: T)
        let equivalents = RaceDistance.all.filter { abs($0.meters - D) > 100 }.map { ($0.name, RunningCalc.predictTime(distance: $0.meters, vdot: vdot)) }

        // Halves and splits from the distance series.
        let series = detail.distance
        func time(at x: Double) -> Double? {
            guard let i = series.firstIndex(where: { $0.v >= x }) else { return nil }
            guard i > 0 else { return series[0].t }
            let p = series[i - 1], q = series[i]
            return p.t + (q.t - p.t) * (x - p.v) / max(0.01, q.v - p.v)
        }
        let start = series.first?.t ?? 0
        let total = a.distance
        var firstHalf: Double?, secondHalf: Double?
        if let mid = time(at: total / 2), let end = time(at: total * 0.999) {
            firstHalf = mid - start
            secondHalf = end - mid
        }
        var splits: [(Int, Double)] = []
        var prev = start
        var k = 1
        while Double(k) * units <= total, let t = time(at: Double(k) * units) {
            splits.append((k, t - prev)); prev = t; k += 1
        }
        let paused = detail.pauses.reduce(0) { $0 + ($1.end - $1.start) }
        var drift: Double?
        if let mid = time(at: total / 2) {
            let h1 = detail.heartRate.filter { $0.t < mid }.map(\.v), h2 = detail.heartRate.filter { $0.t >= mid }.map(\.v)
            if h1.count > 20, h2.count > 20 { drift = (h2.reduce(0, +) / Double(h2.count)) / (h1.reduce(0, +) / Double(h1.count)) - 1 }
        }

        var highlights: [String] = []
        if let previous {
            highlights.append(T < previous ? "New \(name) PR by \(clock(previous - T))." : "\(clock(T - previous)) off your \(name) best (\(clock(previous))).")
        } else if matches {
            highlights.append("Your first recorded \(name) — this is the benchmark now.")
        }
        if let goal { highlights.append(T <= goal ? "Goal hit: \(clock(T)) vs \(clock(goal)) target." : "\(clock(T - goal)) slower than the \(clock(goal)) goal.") }
        if let f = firstHalf, let s = secondHalf {
            let diff = s - f
            if diff < -3 { highlights.append("Negative split — second half \(clock(-diff)) faster. Textbook pacing.") }
            else if diff / max(1, f) > 0.04 { highlights.append("Faded \(Int((diff / f * 100).rounded()))% in the second half. Start a little more conservatively next time.") }
            else { highlights.append("Even pacing: halves within \(clock(abs(diff))).") }
        }
        if let d = drift, d > 0.06 { highlights.append("Heart rate rose \(Int((d * 100).rounded()))% from the first half to the second — fatigue or heat played a part.") }
        if paused > 20 { highlights.append("\(clock(paused)) of pauses are excluded from moving time.") }
        highlights.append("This performance is worth VDOT \(String(format: "%.1f", vdot)).")

        return RaceReport(name: name, distance: D, time: T, goal: goal, previousBest: previous, vdot: vdot, equivalents: equivalents,
                          firstHalf: firstHalf, secondHalf: secondHalf,
                          fastestSplit: splits.min { $0.1 < $1.1 }, slowestSplit: splits.max { $0.1 < $1.1 },
                          hrDrift: drift, highlights: highlights)
    }
}

// MARK: Weekly review

struct WeekReview {
    var start: Date
    var end: Date
    var activities: [ActivitySummary]
    var runDistance: Double
    var rideDistance: Double
    var time: Double
    var elevation: Double
    var load: Double
    var avgLoad4: Double
    var avgTime4: Double
    var avgRunDistance4: Double
    var prs: [(EffortDefinition, RecordEntry)]
    var longest: ActivitySummary?
    var hardest: ActivitySummary?
    var plan: (done: Int, due: Int)?
    var formChange: (Double, Double)?
    var headline: String
    var nextWeek: [String]
}

extension Coach {
    @MainActor
    static func weekReview(_ model: AppModel, containing date: Date = Date()) -> WeekReview? {
        let cal = Calendar.current
        guard let week = cal.dateInterval(of: .weekOfYear, for: date) else { return nil }
        let acts = model.activities.filter { $0.start >= week.start && $0.start < week.end }
        func totals(_ list: [ActivitySummary]) -> (run: Double, time: Double, load: Double) {
            (list.filter { $0.sport == .run }.reduce(0) { $0 + $1.distance }, list.reduce(0) { $0 + $1.movingTime },
             list.reduce(0) { $0 + (model.insights.effort[$1.id] ?? 0) })
        }
        let cur = totals(acts)
        var prior: [(run: Double, time: Double, load: Double)] = []
        for back in 1...4 {
            guard let s = cal.date(byAdding: .weekOfYear, value: -back, to: week.start),
                  let e = cal.date(byAdding: .weekOfYear, value: 1, to: s) else { continue }
            prior.append(totals(model.activities.filter { $0.start >= s && $0.start < e }))
        }
        let avg = { (f: ((run: Double, time: Double, load: Double)) -> Double) in prior.isEmpty ? 0 : prior.map(f).reduce(0, +) / Double(prior.count) }

        var prs: [(EffortDefinition, RecordEntry)] = []
        for sport in [Sport.run, .ride] {
            for d in Efforts.definitions(for: sport) {
                if let best = model.insights.bestEfforts[d.id]?.first, best.date >= week.start, best.date < week.end { prs.append((d, best)) }
            }
        }
        let fitness = model.insights.fitness
        let f0 = fitness.last { $0.date < week.start }?.form
        let f1 = fitness.last { $0.date < week.end }?.form

        var planStats: (Int, Int)?
        if let plan = model.user.plan {
            let due = plan.allWorkouts.filter { $0.kind != .rest && $0.date >= week.start && $0.date < min(week.end, cal.startOfDay(for: Date()).addingTimeInterval(86400)) }
            if !due.isEmpty { planStats = (due.filter { completedRun(for: $0, model: model) != nil }.count, due.count) }
        }

        let loadRatio = avg { $0.load } > 0 ? cur.load / avg { $0.load } : 1
        let headline: String
        if acts.isEmpty { headline = "A rest week. Recovery counts too." }
        else if loadRatio > 1.3 { headline = "A big week — \(Int(((loadRatio - 1) * 100).rounded()))% more load than usual." }
        else if loadRatio < 0.7 { headline = "A lighter week — good for absorbing training." }
        else { headline = "A steady, consistent week." }

        var next: [String] = []
        if let plan = model.user.plan, !plan.isFinished,
           let nextStart = cal.date(byAdding: .weekOfYear, value: 1, to: week.start),
           let nextEnd = cal.date(byAdding: .weekOfYear, value: 1, to: nextStart) {
            let upcoming = plan.allWorkouts.filter { $0.date >= nextStart && $0.date < nextEnd && $0.kind != .rest }
            let key = upcoming.filter { $0.kind.isQuality || $0.kind == .long }
            if let w = plan.week(containing: nextStart) { next.append("\(w.phase.name) phase: \(w.phase.focus)") }
            for w in key.prefix(3) { next.append("\(w.date.formatted(.dateTime.weekday(.wide))): \(w.title)") }
        } else {
            let a = assess(model)
            switch a.status {
            case .veryTired, .tired: next.append("Start next week easy — fatigue is elevated.")
            case .fresh: next.append("You're fresh: a good week for a long run and a quality session.")
            case .detrained: next.append("Rebuild gently with short easy runs.")
            default: next.append("Aim for one quality session and one long run alongside easy days.")
            }
        }

        return WeekReview(start: week.start, end: week.end, activities: acts, runDistance: cur.run,
                          rideDistance: acts.filter { $0.sport == .ride }.reduce(0) { $0 + $1.distance }, time: cur.time,
                          elevation: acts.reduce(0) { $0 + ($1.elevationGain ?? 0) }, load: cur.load,
                          avgLoad4: avg { $0.load }, avgTime4: avg { $0.time }, avgRunDistance4: avg { $0.run },
                          prs: prs, longest: acts.filter(\.hasDistance).max { $0.distance < $1.distance },
                          hardest: acts.max { (model.insights.effort[$0.id] ?? 0) < (model.insights.effort[$1.id] ?? 0) },
                          plan: planStats, formChange: f0.flatMap { a in f1.map { (a, $0) } }, headline: headline, nextWeek: next)
    }
}
