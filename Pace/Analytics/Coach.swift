import SwiftUI

/// Snapshot of a runner's recent training, used for daily suggestions and plan building.
struct RunnerAssessment {
    enum Status { case newRunner, detrained, veryTired, tired, ready, fresh }

    var status: Status
    var daysSinceLastRun: Int?
    var weeklyAvg4: Double
    var weeklyAvg12: Double
    var runsPerWeek4: Double
    var longest4: Double
    var typicalRun: Double
    var vdot: Double
    var vdotSource: String
    var form: Double?
    var hoursSinceHard: Double?
    var daysSinceLong: Int?
    var daysSinceQuality: Int?
    var thisWeekDistance: Double
    /// Recovery signals from Apple Health.
    var sleepLast: Double? = nil
    var sleepAvg7: Double? = nil
    var hrvToday: Double? = nil
    var hrvBaseline: Double? = nil
    var rhrToday: Double? = nil
    var rhrBaseline: Double? = nil
    /// Why recovery signals lowered readiness (nil when they didn't).
    var recoveryNote: String? = nil
    /// Short recovery observations, positive or negative.
    var recoverySignals: [String] = []

    var title: String {
        switch status {
        case .newRunner: "Getting Started"
        case .detrained: "Returning"
        case .veryTired: "Very Fatigued"
        case .tired: "Fatigued"
        case .ready: "Ready to Train"
        case .fresh: "Fresh"
        }
    }

    var color: Color {
        switch status {
        case .newRunner, .detrained: .blue
        case .veryTired: .red
        case .tired: .orange
        case .ready: .green
        case .fresh: .teal
        }
    }

    var symbol: String {
        switch status {
        case .newRunner: "sparkles"
        case .detrained: "arrow.counterclockwise"
        case .veryTired: "battery.25"
        case .tired: "battery.50"
        case .ready: "checkmark.circle.fill"
        case .fresh: "battery.100"
        }
    }

    var message: String {
        if let recoveryNote, status == .tired || status == .veryTired || status == .ready {
            return recoveryNote + (status == .ready ? " Train, but keep the effort in check." : " Keep today easy.")
        }
        return switch status {
        case .newRunner: "No runs found yet. Plans start gently and build from zero."
        case .detrained:
            "Your last run was \(daysSinceLastRun.map { "\($0) days" } ?? "a while") ago and recent volume is well below your norm. We'll rebuild gradually."
        case .veryTired: "Fatigue is high relative to your fitness. Prioritize rest and very easy running."
        case .tired: "You're carrying fatigue from recent hard work. Keep today easy."
        case .ready: "Training load is balanced. Good day for planned work."
        case .fresh: "You're well rested — a great day for a quality session or long run."
        }
    }

    var isFatigued: Bool { status == .tired || status == .veryTired }
}

/// Training paces derived from a VDOT.
struct TrainingPaces {
    let vdot: Double
    func v(_ f: Double) -> Double { RunningCalc.velocity(atVO2: vdot * f) }
    var recovery: (Double, Double) { (v(0.62), v(0.57)) }
    var easy: (Double, Double) { (v(0.72), v(0.63)) }
    var marathon: (Double, Double) { (v(0.83), v(0.80)) }
    var threshold: (Double, Double) { (v(0.88), v(0.86)) }
    var interval: (Double, Double) { (v(0.99), v(0.96)) }
    var repetition: (Double, Double) { (v(1.08), v(1.04)) }
}

enum Coach {
    // MARK: Assessment

    @MainActor
    static func assess(_ model: AppModel, now: Date = Date()) -> RunnerAssessment {
        let cal = Calendar.current
        let runs = model.activities.filter { $0.sport == .run && $0.hasDistance }
        let day: TimeInterval = 86400
        func sum(_ days: Double) -> Double { runs.filter { $0.start > now.addingTimeInterval(-days * day) }.reduce(0) { $0 + $1.distance } }
        let recent4 = runs.filter { $0.start > now.addingTimeInterval(-28 * day) }
        let recent6 = runs.filter { $0.start > now.addingTimeInterval(-42 * day) }
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now

        func isHard(_ a: ActivitySummary) -> Bool {
            let tag = model.annotation(for: a.id).tag
            if tag == .race || tag == .workout { return true }
            guard let e = model.insights.effort[a.id], a.movingTime > 600 else { return false }
            return e / (a.movingTime / 3600) > 95
        }
        let lastHard = runs.first(where: isHard)
        let typical = SeriesMath.percentile(recent6.map(\.distance), 0.5) ?? SeriesMath.percentile(runs.prefix(10).map(\.distance), 0.5) ?? 3000
        let longest4 = recent4.map(\.distance).max() ?? 0
        let lastLong = runs.first { $0.distance >= max(typical * 1.35, 10000) }
        let daysSince: (Date?) -> Int? = { d in d.map { cal.dateComponents([.day], from: cal.startOfDay(for: $0), to: cal.startOfDay(for: now)).day ?? 0 } }

        // VDOT: best recent effort, otherwise estimated from typical easy pace.
        var vdot = 35.0
        var source = "Default beginner paces"
        if let est = VDOTEstimate.current(model) {
            vdot = est.vdot
            source = "Your \(est.effort.name) on \(est.entry.date.formatted(date: .abbreviated, time: .omitted))"
        } else if let speed = SeriesMath.percentile(recent6.map(\.avgSpeed), 0.5), speed > 1.5 {
            let vm = speed * 60
            vdot = max(25, (-4.60 + 0.182258 * vm + 0.000104 * vm * vm) / 0.68)
            source = "Estimated from your recent easy pace"
        }

        let form = model.insights.fitness.last?.form
        let daysSinceLast = daysSince(runs.first?.start)
        let w4 = sum(28) / 4, w12 = sum(84) / 12
        let hoursSinceHard = lastHard.map { now.timeIntervalSince($0.end) / 3600 }

        let status: RunnerAssessment.Status
        if runs.isEmpty {
            status = .newRunner
        } else if (daysSinceLast ?? 99) >= 14 || (w12 > 5000 && w4 < 0.45 * w12) {
            status = .detrained
        } else if let f = form, f < -30 {
            status = .veryTired
        } else if (form ?? 0) < -15 || (hoursSinceHard ?? 99) < 30 {
            status = .tired
        } else if (form ?? 0) > 10 {
            status = .fresh
        } else {
            status = .ready
        }

        var result = RunnerAssessment(
            status: status, daysSinceLastRun: daysSinceLast, weeklyAvg4: w4, weeklyAvg12: w12,
            runsPerWeek4: Double(recent4.count) / 4, longest4: longest4, typicalRun: max(typical, 3000),
            vdot: vdot, vdotSource: source, form: form, hoursSinceHard: hoursSinceHard,
            daysSinceLong: daysSince(lastLong?.start), daysSinceQuality: daysSince(lastHard?.start),
            thisWeekDistance: runs.filter { $0.start >= weekStart }.reduce(0) { $0 + $1.distance }
        )
        applyRecovery(&result, trends: model.trends, now: now)
        return result
    }

    /// Sleep, HRV and resting HR versus your own baselines. Two or more poor signals lower readiness one step.
    static func applyRecovery(_ a: inout RunnerAssessment, trends t: HealthTrends, now: Date) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func latest(_ v: [DatedValue], within days: Int) -> DatedValue? {
            v.last.flatMap { cal.dateComponents([.day], from: cal.startOfDay(for: $0.date), to: today).day ?? 99 <= days ? $0 : nil }
        }
        func baseline(_ v: [DatedValue], excluding d: Date?) -> Double? {
            let from = cal.date(byAdding: .day, value: -30, to: today) ?? today
            let vals = v.filter { $0.date >= from && $0.date != d }.map(\.value)
            return vals.count >= 7 ? vals.reduce(0, +) / Double(vals.count) : nil
        }
        var poor: [String] = []
        var good: [String] = []
        if let s = latest(t.sleep, within: 0) {
            a.sleepLast = s.value
            let week = t.sleep.filter { $0.date < s.date && $0.date >= (cal.date(byAdding: .day, value: -7, to: today) ?? today) }.map(\.value)
            a.sleepAvg7 = week.isEmpty ? nil : week.reduce(0, +) / Double(week.count)
            let h = String(format: "%.1f", s.value)
            if s.value < 6 || (a.sleepAvg7.map { s.value < $0 - 1.25 } ?? false) { poor.append("you slept \(h) h") }
            else if s.value >= 7.5 { good.append("Good sleep (\(h) h)") }
        }
        if let h = latest(t.hrv, within: 1), let b = baseline(t.hrv, excluding: h.date) {
            a.hrvToday = h.value; a.hrvBaseline = b
            let pct = Int(((h.value / b - 1) * 100).rounded())
            if h.value < b * 0.88 { poor.append("HRV is \(abs(pct))% below your baseline") }
            else if h.value > b * 1.05 { good.append("HRV \(pct)% above baseline") }
        }
        if let r = latest(t.restingHR, within: 1), let b = baseline(t.restingHR, excluding: r.date) {
            a.rhrToday = r.value; a.rhrBaseline = b
            let diff = Int((r.value - b).rounded())
            if r.value > b + 4 { poor.append("resting HR is \(diff) bpm above normal") }
            else if r.value <= b - 1 { good.append("Resting HR normal") }
        }
        a.recoverySignals = poor.map { $0.prefix(1).uppercased() + $0.dropFirst() } + good
        guard poor.count >= 2 else {
            if poor.count == 1, a.status == .fresh { a.status = .ready }
            return
        }
        let before = a.status
        switch a.status {
        case .fresh: a.status = .ready
        case .ready: a.status = .tired
        case .tired: a.status = .veryTired
        default: break
        }
        if a.status != before {
            let list = poor.count > 2 ? poor.dropLast().joined(separator: ", ") + " and " + poor.last! : poor.joined(separator: " and ")
            a.recoveryNote = "Your body isn't fully recovered: " + list + "."
        }
    }

    // MARK: Workout builders

    static func step(_ kind: StepKind, _ label: String, distance: Double? = nil, duration: Double? = nil, repeats: Int = 1,
                     pace: (Double, Double)? = nil, recovery: String? = nil, zone: Int? = nil,
                     recoveryMeters: Double? = nil, recoverySeconds: Double? = nil, power: (Double, Double)? = nil) -> WorkoutStep {
        WorkoutStep(kind: kind, label: label, distance: distance, duration: duration, repeats: repeats,
                    fast: pace?.0, slow: pace?.1, recoveryText: recovery, zone: zone,
                    powerLow: power?.0, powerHigh: power?.1, recoveryMeters: recoveryMeters, recoverySeconds: recoverySeconds)
    }

    static func total(_ steps: [WorkoutStep], paces: TrainingPaces) -> Double {
        steps.reduce(0) { acc, s in
            let one = s.distance ?? (s.duration ?? 0) * (s.fast ?? paces.easy.0)
            let rec: Double = s.repeats > 1 ? Double(s.repeats - 1) * 300 : 0
            return acc + one * Double(s.repeats) + rec
        }
    }

    static func build(_ kind: WorkoutKind, distance d: Double, paces p: TrainingPaces, goalSpeed: Double?, date: Date,
                      longFinishFraction: Double = 0) -> PlannedWorkout {
        let round100 = { (x: Double) in (x / 100).rounded() * 100 }
        var steps: [WorkoutStep] = []
        var purpose = ""
        var main = p.easy
        switch kind {
        case .rest:
            purpose = "Recovery is when the adaptation happens. Walk, stretch or cross-train lightly."
            return PlannedWorkout(date: date, kind: .rest, title: kind.name, purpose: purpose, distance: 0, steps: [])
        case .recovery:
            main = p.recovery
            steps = [step(.run, "Very easy", distance: round100(d), pace: p.recovery, zone: 1)]
            purpose = "Gentle blood flow to recover. Slower than feels necessary — conversation pace."
        case .easy:
            steps = [step(.run, "Easy", distance: round100(d), pace: p.easy, zone: 2)]
            purpose = "Aerobic base. Fully conversational; the pace should feel comfortable throughout."
        case .steady:
            let steady = (p.marathon.1 * 0.98, p.easy.0)
            steps = [step(.run, "Easy", distance: 1500, pace: p.easy, zone: 2),
                     step(.run, "Steady", distance: round100(max(1500, d - 2500)), pace: steady, zone: 3),
                     step(.cooldown, "Easy", distance: 1000, pace: p.easy, zone: 2)]
            main = steady
            purpose = "A normal, moderate run — a bit quicker than easy. Keeps the engine ticking without digging a hole."
        case .strides:
            steps = [step(.run, "Easy", distance: round100(max(3000, d - 600)), pace: p.easy, zone: 2),
                     step(.work, "Strides", duration: 20, repeats: 6, pace: p.repetition, recovery: "Walk/jog back 60 s", zone: 4, recoverySeconds: 60)]
            purpose = "Easy aerobic running plus short relaxed strides to sharpen form and leg speed."
        case .long:
            let f = max(0, min(0.4, longFinishFraction))
            if f > 0, let g = goalSpeed {
                steps = [step(.run, "Easy", distance: round100(d * (1 - f)), pace: p.easy, zone: 2),
                         step(.work, "Goal pace finish", distance: round100(d * f), pace: (g * 1.01, g * 0.98), zone: 3)]
                purpose = "Your key endurance run, finishing at goal race pace on tired legs."
            } else {
                steps = [step(.run, "Long easy", distance: round100(d), pace: p.easy, zone: 2)]
                purpose = "Builds endurance, fat use and durability. Keep it easy — time on feet matters most."
            }
        case .progression:
            let third = round100(d / 3)
            steps = [step(.run, "Easy", distance: third, pace: p.easy, zone: 2),
                     step(.run, "Steady", distance: third, pace: p.marathon, zone: 3),
                     step(.work, "Strong", distance: third, pace: p.threshold, zone: 4)]
            main = p.marathon
            purpose = "Start easy and finish strong — teaches pacing and running fast when tired."
        case .tempo:
            let tempo = round100(min(10000, max(3000, (d - 3500) )))
            steps = [step(.warmup, "Warm-up", distance: 2000, pace: p.easy, zone: 2),
                     step(.work, "Tempo", distance: tempo, pace: p.threshold, zone: 4),
                     step(.cooldown, "Cool-down", distance: 1500, pace: p.recovery, zone: 1)]
            main = p.threshold
            purpose = "Sustained comfortably-hard running at threshold — raises the pace you can hold for an hour."
        case .threshold:
            let reps = max(3, min(6, Int((d - 3500) / 1600)))
            steps = [step(.warmup, "Warm-up", distance: 2000, pace: p.easy, zone: 2),
                     step(.work, "Threshold reps", distance: 1600, repeats: reps, pace: p.threshold, recovery: "60 s easy jog", zone: 4, recoverySeconds: 60),
                     step(.cooldown, "Cool-down", distance: 1500, pace: p.recovery, zone: 1)]
            main = p.threshold
            purpose = "Cruise intervals at threshold with short rests — lots of quality time at a controlled effort."
        case .intervals:
            let rep: Double = p.vdot >= 50 ? 1000 : 800
            let reps = max(4, min(8, Int((d - 4000) / (rep + 400))))
            steps = [step(.warmup, "Warm-up", distance: 2500, pace: p.easy, zone: 2),
                     step(.work, "Intervals", distance: rep, repeats: reps, pace: p.interval, recovery: "400 m easy jog", zone: 5, recoveryMeters: 400),
                     step(.cooldown, "Cool-down", distance: 1500, pace: p.recovery, zone: 1)]
            main = p.interval
            purpose = "Hard reps at VO₂max pace — boosts your aerobic ceiling and 5K/10K speed."
        case .hills:
            let reps = p.vdot >= 45 ? 10 : 8
            steps = [step(.warmup, "Warm-up", distance: 2500, pace: p.easy, zone: 2),
                     step(.work, "Hill repeats", duration: 60, repeats: reps, recovery: "Jog back down", zone: 4, recoverySeconds: 90),
                     step(.cooldown, "Cool-down", distance: 2000, pace: p.recovery, zone: 1)]
            main = p.interval
            purpose = "Uphill efforts at a hard but controlled effort — strength and power with low impact."
        case .racePace:
            let g = goalSpeed ?? p.threshold.0
            let rep: Double = (goalSpeed.map { _ in d } ?? d) > 14000 ? 3000 : 1000
            let reps = max(3, min(rep >= 3000 ? 4 : 6, Int((d - 3500) / (rep + 300))))
            steps = [step(.warmup, "Warm-up", distance: 2000, pace: p.easy, zone: 2),
                     step(.work, "Goal pace", distance: rep, repeats: reps, pace: (g * 1.02, g * 0.99), recovery: "90 s easy jog", zone: 4, recoverySeconds: 90),
                     step(.cooldown, "Cool-down", distance: 1500, pace: p.recovery, zone: 1)]
            main = (g * 1.02, g * 0.99)
            purpose = "Rehearse goal race pace so it feels familiar and controlled on race day."
        case .race:
            let g = goalSpeed ?? p.threshold.0
            steps = [step(.warmup, "Warm-up jog", distance: 1500, pace: p.easy, zone: 2),
                     step(.work, "Race", distance: d, pace: (g * 1.01, g * 0.99), zone: 4)]
            main = (g * 1.01, g * 0.99)
            purpose = "Race day. Start controlled, settle into goal pace, and finish strong."
        case .rideRecovery, .rideEndurance, .rideTempo, .sweetSpot, .rideThreshold, .rideVO2, .ftpTest:
            return buildRide(kind, minutes: d / 1000 * 3, ftp: nil, date: date)
        }
        let dist = kind == .race ? d : total(steps, paces: p)
        return PlannedWorkout(date: date, kind: kind, title: kind.name, purpose: purpose, distance: dist, steps: steps,
                              fast: main.0, slow: main.1)
    }

    /// Time- and power-based ride. `ftp` nil gives heart-rate guidance only.
    static func buildRide(_ kind: WorkoutKind, minutes: Double, ftp: Double?, date: Date) -> PlannedWorkout {
        func pw(_ lo: Double, _ hi: Double) -> (Double, Double)? { ftp.map { (($0 * lo).rounded(), ($0 * hi).rounded()) } }
        let total = max(30, minutes) * 60
        var steps: [WorkoutStep] = []
        var purpose = ""
        func wu(_ m: Double = 10) -> WorkoutStep { step(.warmup, "Warm-up", duration: m * 60, zone: 2, power: pw(0.5, 0.65)) }
        func cd(_ m: Double = 10) -> WorkoutStep { step(.cooldown, "Cool-down", duration: m * 60, zone: 1, power: pw(0.4, 0.55)) }
        switch kind {
        case .rideRecovery:
            steps = [step(.run, "Very easy spin", duration: total, zone: 1, power: pw(0.4, 0.55))]
            purpose = "Spin the legs out. Light pressure on the pedals, high cadence."
        case .rideEndurance:
            steps = [step(.run, "Endurance", duration: total, zone: 2, power: pw(0.56, 0.75))]
            purpose = "Zone 2 aerobic base — the foundation of a higher FTP. Steady and conversational."
        case .rideTempo:
            let work = max(20, min(60, minutes - 25)) * 60
            steps = [wu(), step(.work, "Tempo", duration: work, zone: 3, power: pw(0.76, 0.87)), cd(max(10, (minutes - 10 - work / 60).rounded()))]
            purpose = "Sustained tempo: comfortably hard, builds muscular endurance."
        case .sweetSpot:
            let reps = minutes >= 75 ? 3 : 2
            let len: Double = minutes >= 90 ? 20 : minutes >= 60 ? 15 : 12
            steps = [wu(), step(.work, "Sweet spot", duration: len * 60, repeats: reps, recovery: "5 min easy", zone: 4,
                                recoverySeconds: 300, power: pw(0.88, 0.94)), cd()]
            purpose = "Just under threshold — the most FTP gain per unit of fatigue."
        case .rideThreshold:
            let reps = minutes >= 80 ? 3 : 2
            steps = [wu(15), step(.work, "Threshold", duration: (minutes >= 80 ? 15 : 12) * 60, repeats: reps, recovery: "5 min easy", zone: 4,
                                  recoverySeconds: 300, power: pw(0.95, 1.02)), cd()]
            purpose = "Efforts right at FTP. Raises the power you can hold for an hour."
        case .rideVO2:
            steps = [wu(15), step(.work, "VO₂max", duration: 240, repeats: 5, recovery: "4 min easy", zone: 5,
                                  recoverySeconds: 240, power: pw(1.08, 1.18)), cd()]
            purpose = "Hard 4-minute efforts. Lifts your aerobic ceiling so threshold has room to grow."
        case .ftpTest:
            steps = [step(.warmup, "Warm-up", duration: 900, zone: 2, power: pw(0.5, 0.65)),
                     step(.work, "Openers", duration: 60, repeats: 3, recovery: "1 min easy", zone: 4, recoverySeconds: 60, power: pw(1.0, 1.1)),
                     step(.run, "Easy", duration: 300, zone: 1, power: pw(0.45, 0.55)),
                     step(.work, "20-min all-out", duration: 1200, zone: 5),
                     step(.cooldown, "Cool-down", duration: 600, zone: 1)]
            purpose = "Ride the 20 minutes as hard as you can sustain — start a touch conservative. Pace sets your FTP to 95% of the 20-minute average power automatically."
        default:
            steps = [step(.run, "Endurance", duration: total, zone: 2, power: pw(0.56, 0.75))]
        }
        let secs = steps.reduce(0.0) { acc, s in
            acc + (s.duration ?? 0) * Double(s.repeats) + (s.recoverySeconds ?? 0) * Double(max(0, s.repeats - 1))
        }
        let main = steps.first { $0.kind == .work } ?? steps.first
        var w = PlannedWorkout(date: date, kind: kind, title: kind.name, purpose: purpose, distance: 0, steps: steps)
        w.duration = secs
        if let lo = main?.powerLow, let hi = main?.powerHigh { w.purpose += " Target \(Int(lo))–\(Int(hi)) W." }
        return w
    }

    // MARK: Today's run

    struct Suggestion {
        var workout: PlannedWorkout
        var reasons: [String]
    }

    static func suggestToday(_ a: RunnerAssessment, forcing: WorkoutKind? = nil, scale: Double = 1, now: Date = Date()) -> Suggestion {
        let p = TrainingPaces(vdot: a.vdot)
        let typical = a.typicalRun
        var reasons: [String] = []
        var kind: WorkoutKind
        var d = typical

        switch a.status {
        case .newRunner:
            kind = .easy; d = 3000
            reasons.append("No runs yet, so start with an easy 3 km to set a baseline.")
        case .detrained:
            kind = .easy; d = max(3000, typical * 0.6)
            reasons.append("Your last run was \(a.daysSinceLastRun ?? 0) days ago. Ease back in at a shorter, easy distance.")
        case .veryTired:
            kind = (a.hoursSinceHard ?? 99) < 24 ? .rest : .recovery; d = typical * 0.5
            reasons.append("Fatigue is high (form \(Int(a.form ?? 0))). Your body needs recovery to absorb recent training.")
        case .tired:
            kind = .recovery; d = typical * 0.65
            if let h = a.hoursSinceHard, h < 40 { reasons.append("You did a hard session \(Int(h)) hours ago — recover before the next one.") }
            else { reasons.append("Fatigue is elevated (form \(Int(a.form ?? 0))). An easy day keeps you progressing.") }
        case .ready, .fresh:
            let weekday = Calendar.current.component(.weekday, from: now)
            let weekend = weekday == 1 || weekday == 7
            if a.weeklyAvg4 > 0, a.thisWeekDistance > a.weeklyAvg4 * 1.15 {
                kind = .easy; d = typical * 0.8
                reasons.append("You've already run \(Int(a.thisWeekDistance / 1000)) km this week — more than usual. Keep it easy.")
            } else if (a.daysSinceLong ?? 99) >= 6 && (weekend || (a.daysSinceLong ?? 99) >= 9) {
                kind = .long
                let cap = max(a.weeklyAvg4, typical * 3) * 0.4
                d = min(max(a.longest4 * 1.05, typical * 1.5), max(cap, typical * 1.3))
                reasons.append("Your last long run was \(a.daysSinceLong.map { "\($0) days" } ?? "a while") ago. Time for endurance.")
            } else if (a.daysSinceQuality ?? 99) >= 3 && (a.form ?? 0) > -15 {
                let rotation: [WorkoutKind] = [.tempo, .intervals, .threshold, .progression]
                let dayIndex = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0
                kind = rotation[dayIndex % rotation.count]
                d = max(typical * 1.1, 7000)
                reasons.append("No hard session in \(a.daysSinceQuality.map { "\($0) days" } ?? "a while") and you're recovered — a quality workout will move fitness forward.")
            } else if (a.daysSinceQuality ?? 99) >= 5 {
                kind = .strides
                reasons.append("A steady easy day with strides keeps your legs sharp.")
            } else {
                kind = .easy
                reasons.append("You trained hard recently — today builds aerobic base without adding much fatigue.")
            }
            if a.status == .fresh { reasons.append("You're fresh (form +\(Int(a.form ?? 0))).") }
        }

        if let f = forcing, f != kind {
            kind = f
            switch f {
            case .recovery: d = typical * 0.65
            case .long: d = max(a.longest4, typical * 1.5)
            case .tempo, .threshold, .intervals, .hills, .progression: d = max(typical * 1.1, 7000)
            default: d = typical
            }
            reasons.insert("You picked a \(f.name.lowercased()). Distance and paces are fitted to your current fitness.", at: 0)
            if a.status == .tired || a.status == .veryTired, f.isQuality {
                reasons.append("⚠︎ You're fatigued — consider shortening it or going easy.")
            }
        }
        if let note = a.recoveryNote, forcing == nil { reasons.insert(note, at: min(1, reasons.count)) }
        d *= scale
        reasons.append("Paces are based on VDOT \(String(format: "%.1f", a.vdot)) (\(a.vdotSource.lowercased())).")
        let w = build(kind, distance: max(2000, d), paces: p, goalSpeed: nil, date: Calendar.current.startOfDay(for: now))
        return Suggestion(workout: w, reasons: reasons)
    }

    // MARK: Plans

    struct PlanRequest {
        var race: RaceDistance
        var weeks: Int
        var runsPerWeek: Int
        var longRunWeekday: Int
        var startDate: Date
        var goalKind: PlanGoalKind
        var customTime: Double?
    }

    static func recommendedWeeks(_ race: RaceDistance, _ a: RunnerAssessment) -> Int {
        var w: Int = switch race.id { case "5k": 8; case "10k": 10; case "half": 12; default: 16 }
        if a.status == .detrained || a.status == .newRunner { w += race.meters > 20000 ? 4 : 2 }
        if a.weeklyAvg4 < race.meters * (race.meters > 20000 ? 1.0 : 2.0) { w += 2 }
        return min(24, w)
    }

    static func targetTime(_ race: RaceDistance, kind: PlanGoalKind, custom: Double?, a: RunnerAssessment, pr: Double?) -> Double? {
        switch kind {
        case .finish: return nil
        case .current: return RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)
        case .pr: return (pr ?? RunningCalc.predictTime(distance: race.meters, vdot: a.vdot)) * 0.98
        case .custom: return custom
        }
    }

    struct Feasibility {
        let label: String
        let color: Color
        let message: String
        let requiredVDOT: Double
    }

    static func feasibility(_ race: RaceDistance, time: Double, weeks: Int, a: RunnerAssessment) -> Feasibility {
        let req = RunningCalc.vdot(distance: race.meters, time: time)
        let gainPerWeek = a.status == .detrained ? 0.45 : 0.3
        let possible = min(7, gainPerWeek * Double(weeks))
        let need = req - a.vdot
        if need <= 0.05 {
            return .init(label: "Within Reach", color: .green, message: "Your current fitness already supports this time. The plan sharpens you for race day.", requiredVDOT: req)
        }
        let r = need / max(possible, 0.1)
        switch r {
        case ..<0.6: return .init(label: "Realistic", color: .green, message: "Needs +\(String(format: "%.1f", need)) VDOT — very achievable in \(weeks) weeks with consistent training.", requiredVDOT: req)
        case ..<1.0: return .init(label: "Challenging", color: .orange, message: "Needs +\(String(format: "%.1f", need)) VDOT. Achievable if you hit most sessions.", requiredVDOT: req)
        case ..<1.5: return .init(label: "Ambitious", color: .red, message: "Needs +\(String(format: "%.1f", need)) VDOT — a stretch in \(weeks) weeks. Consider a longer plan.", requiredVDOT: req)
        default: return .init(label: "Unlikely", color: .red, message: "Needs +\(String(format: "%.1f", need)) VDOT, more than \(weeks) weeks usually allows. Choose a slower target or more weeks.", requiredVDOT: req)
        }
    }

    static func generate(_ r: PlanRequest, a: RunnerAssessment, targetTime: Double?) -> TrainingPlan {
        let cal = Calendar.current
        let D = r.race.meters
        let N = max(4, r.weeks)
        let firstWeek = planWeekStart(for: r.startDate, longRunWeekday: r.longRunWeekday)
        let startDay = cal.startOfDay(for: r.startDate)

        // Volumes
        let (minPeak, maxPeak, longCap): (Double, Double, Double) = switch r.race.id {
        case "5k": (28000, 45000, 14000)
        case "10k": (38000, 58000, 18000)
        case "half": (48000, 72000, 22000)
        default: (60000, 95000, 32000)
        }
        let floor = Double(r.runsPerWeek) * 4000
        var startWeekly = a.status == .detrained ? max(floor, 0.7 * a.weeklyAvg12) : max(floor, a.weeklyAvg4, 0.8 * a.weeklyAvg12)
        let taperWeeks = r.race.meters > 40000 ? (N >= 14 ? 3 : 2) : r.race.meters > 20000 ? (N >= 10 ? 2 : 1) : 1
        let nTrain = max(2, N - taperWeeks)
        var peak = minPeak + (maxPeak - minPeak) * Double(r.runsPerWeek - 3) / 3
        peak = min(peak, startWeekly * pow(1.08, Double(nTrain - 1)))
        peak = max(peak, startWeekly * 1.05)
        startWeekly = min(startWeekly, peak * 0.9)

        let targetVDOT = targetTime.map { RunningCalc.vdot(distance: D, time: $0) } ?? a.vdot + min(2, 0.15 * Double(N))
        let goalSpeed = D / (targetTime ?? RunningCalc.predictTime(distance: D, vdot: targetVDOT))
        let baseWeeks = Int((Double(nTrain) * 0.4).rounded()), buildWeeks = Int((Double(nTrain) * 0.35).rounded())
        let longFrac = r.race.meters > 40000 ? 0.36 : r.race.meters > 20000 ? 0.32 : 0.3
        let isLong = D > 20000

        let offsets: [Int: WorkoutKind] = switch r.runsPerWeek {
        case ...3: [2: .tempo, 4: .easy]
        case 4: [2: .tempo, 3: .easy, 5: .easy]
        case 5: [1: .recovery, 2: .tempo, 4: .threshold, 5: .easy]
        default: [1: .recovery, 2: .tempo, 3: .easy, 4: .threshold, 5: .easy]
        }

        var weeks: [PlanWeek] = []
        for i in 0..<N {
            let weekStart = cal.date(byAdding: .day, value: 7 * i, to: firstWeek)!
            let phase: PlanPhase
            var volume: Double
            if i == N - 1 {
                phase = .race; volume = peak * 0.45
            } else if i >= nTrain {
                phase = .taper; volume = peak * (i == nTrain ? 0.75 : 0.6)
            } else {
                phase = i < baseWeeks ? .base : i < baseWeeks + buildWeeks ? .build : .peak
                volume = startWeekly + (peak - startWeekly) * Double(i) / Double(max(1, nTrain - 1))
            }
            let cutback = phase != .race && phase != .taper && i % 4 == 3 && i < nTrain - 1
            if cutback { volume *= 0.8 }
            let progress = min(1, Double(i) / Double(max(1, nTrain - 1)))
            let p = TrainingPaces(vdot: a.vdot + (targetVDOT - a.vdot) * progress)

            var long = min(longCap, max(6000, a.typicalRun * 1.1, volume * longFrac, a.longest4 * 0.8))
            if phase == .taper { long *= 0.7 }
            let q = min(14000, max(6000, volume * 0.18))

            func q1() -> WorkoutKind {
                switch phase {
                case .base: return i < baseWeeks / 2 ? .strides : .hills
                case .build: return isLong ? .threshold : .intervals
                case .peak, .taper: return .racePace
                case .race: return .racePace
                }
            }
            func q2() -> WorkoutKind {
                switch phase {
                case .base: return i < baseWeeks / 2 ? .easy : .progression
                case .build: return .tempo
                case .peak: return isLong ? .tempo : .threshold
                case .taper, .race: return .strides
                }
            }

            var workouts: [PlannedWorkout] = []
            let slots = offsets.count + 1
            let qualityCount = offsets.values.filter { $0 == .tempo || $0 == .threshold }.count
            let recovery = max(3000, volume * 0.1)
            let fixed = long + q * Double(qualityCount) + (offsets.values.contains(.recovery) ? recovery : 0)
            let easyCount = max(1, slots - 1 - qualityCount - (offsets.values.contains(.recovery) ? 1 : 0))
            let easy = max(3000, (volume - fixed) / Double(easyCount))

            for dayOffset in 0..<7 {
                let date = cal.date(byAdding: .day, value: dayOffset, to: weekStart)!
                guard date >= startDay else { continue }
                let rel = (cal.component(.weekday, from: date) - r.longRunWeekday + 7) % 7
                var w: PlannedWorkout
                if phase == .race {
                    switch rel {
                    case 0: w = build(.race, distance: D, paces: p, goalSpeed: targetTime == nil ? nil : goalSpeed, date: date)
                        w.title = "\(r.race.name) Race"
                        if let t = targetTime { w.purpose = "Goal: \(Self.clock(t)). Start controlled, settle into goal pace, finish strong." }
                    case 6: w = build(.strides, distance: 3500, paces: p, goalSpeed: nil, date: date); w.title = "Shakeout + Strides"
                    case 2: w = build(.racePace, distance: 6000, paces: p, goalSpeed: goalSpeed, date: date); w.title = "Race-Pace Tune-Up"
                    default:
                        if offsets[rel] != nil, rel != 1 { w = build(.easy, distance: max(3000, easy * 0.7), paces: p, goalSpeed: nil, date: date) }
                        else { w = build(.rest, distance: 0, paces: p, goalSpeed: nil, date: date) }
                    }
                } else if rel == 0 {
                    let finish = (phase == .peak && isLong) ? 0.3 : 0
                    w = build(.long, distance: long, paces: p, goalSpeed: goalSpeed, date: date, longFinishFraction: finish)
                } else if let slot = offsets[rel] {
                    switch slot {
                    case .tempo: w = build(cutback ? .strides : q1(), distance: cutback ? easy : q, paces: p, goalSpeed: goalSpeed, date: date)
                    case .threshold: w = build(cutback ? .easy : q2(), distance: cutback ? easy : q, paces: p, goalSpeed: goalSpeed, date: date)
                    case .recovery: w = build(.recovery, distance: recovery, paces: p, goalSpeed: nil, date: date)
                    default: w = build(.easy, distance: easy, paces: p, goalSpeed: nil, date: date)
                    }
                    if r.runsPerWeek <= 4, slot == .easy, rel == 4, phase == .build || phase == .peak {
                        w = build(q2(), distance: q, paces: p, goalSpeed: goalSpeed, date: date)
                    }
                } else {
                    w = build(.rest, distance: 0, paces: p, goalSpeed: nil, date: date)
                }
                workouts.append(w)
            }
            weeks.append(PlanWeek(index: i, phase: phase, start: weekStart,
                                  targetDistance: workouts.reduce(0) { $0 + $1.distance }, isCutback: cutback, workouts: workouts))
        }

        let raceDate = weeks.last?.workouts.first { $0.kind == .race }?.date ?? cal.date(byAdding: .day, value: 7 * N - 1, to: firstWeek)!
        return TrainingPlan(goal: PlanGoal(distance: D, distanceName: r.race.name, kind: r.goalKind, targetTime: targetTime),
                            createdAt: Date(), startDate: startDay, raceDate: raceDate, runsPerWeek: r.runsPerWeek,
                            longRunWeekday: r.longRunWeekday, startVDOT: a.vdot, targetVDOT: targetVDOT,
                            startWeekly: startWeekly, peakWeekly: peak, weeks: weeks)
    }

    /// Plan weeks run from the day after the long run through the long-run day, so race day ends the final week.
    static func planWeekStart(for date: Date, longRunWeekday: Int) -> Date {
        let cal = Calendar.current
        let afterLong = longRunWeekday % 7 + 1
        var d = cal.startOfDay(for: date)
        while cal.component(.weekday, from: d) != afterLong { d = cal.date(byAdding: .day, value: -1, to: d)! }
        return d
    }

    // MARK: Progress

    @MainActor
    static func completedRun(for w: PlannedWorkout, model: AppModel) -> ActivitySummary? {
        guard w.kind != .rest else { return nil }
        let cal = Calendar.current
        return model.activities.filter { $0.sport == w.sport && cal.isDate($0.start, inSameDayAs: w.date) }
            .max { $0.movingTime < $1.movingTime }
    }

    @MainActor
    static func adherence(_ plan: TrainingPlan, model: AppModel) -> (done: Int, due: Int) {
        let today = Calendar.current.startOfDay(for: Date())
        let due = plan.allWorkouts.filter { $0.kind != .rest && $0.date < today }
        return (due.filter { completedRun(for: $0, model: model) != nil }.count, due.count)
    }

    static func clock(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}
