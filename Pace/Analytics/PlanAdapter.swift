import Foundation

/// Keeps an active plan in step with how you're actually recovering: hard sessions move off days you're
/// fatigued, missed sessions are rescheduled when there's room, and long runs shrink when you're run down.
extension Coach {
    /// Paces a plan was using in a given week.
    static func paces(_ plan: TrainingPlan, week: Int) -> TrainingPaces {
        let progress = min(1, Double(week) / Double(max(1, plan.weeks.count - 2)))
        return TrainingPaces(vdot: plan.startVDOT + (plan.targetVDOT - plan.startVDOT) * progress)
    }

    /// An easy session to stand in for a hard one.
    static func easyStandIn(for w: PlannedWorkout, plan: TrainingPlan, week: Int, veryTired: Bool, date: Date) -> PlannedWorkout {
        if w.isRide {
            let mins = (w.duration ?? 3600) / 60
            return buildRide(veryTired ? .rideRecovery : .rideEndurance, minutes: max(30, mins * (veryTired ? 0.5 : 0.75)),
                             ftp: plan.startFTP, date: date)
        }
        let d = max(3000, (w.kind.isEasy ? w.distance : w.distance * 0.7) * (veryTired ? 0.7 : 1))
        return build(veryTired ? .recovery : .easy, distance: d, paces: paces(plan, week: week), goalSpeed: nil, date: date)
    }

    @MainActor
    static func adapt(_ original: TrainingPlan, a: RunnerAssessment, model: AppModel, now: Date = Date()) -> TrainingPlan? {
        guard !original.isFinished else { return nil }
        var plan = original
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let lastHardDay = cal.date(byAdding: .day, value: -2, to: plan.raceDate) ?? plan.raceDate
        func weekday(_ d: Date) -> String { d.formatted(.dateTime.weekday(.wide)) }

        var idx: [(Int, Int)] = []
        for (wi, w) in plan.weeks.enumerated() { for di in w.workouts.indices { idx.append((wi, di)) } }
        idx.sort { plan[$0].date < plan[$1].date }
        guard let todayPos = idx.firstIndex(where: { cal.isDate(plan[$0].date, inSameDayAs: today) }) ?? idx.firstIndex(where: { plan[$0].date > today })
        else { return nil }

        func hardOrLong(_ k: Int, ignoring skip: Int) -> Bool {
            guard k >= 0, k < idx.count, k != skip else { return false }
            let w = plan[idx[k]]
            return w.kind.isQuality || w.kind == .long
        }
        /// First easy day from `start` (within `days`) that can take a hard session without stacking hard days.
        func slot(from start: Int, within days: Int, leaving skip: Int) -> Int? {
            guard start < idx.count, let limit = cal.date(byAdding: .day, value: days, to: plan[idx[start]].date) else { return nil }
            for k in start..<idx.count {
                let w = plan[idx[k]]
                if w.date > limit || w.date > lastHardDay { break }
                guard w.kind.isEasy, w.sport == plan[idx[skip]].sport else { continue }
                if hardOrLong(k - 1, ignoring: skip) || hardOrLong(k + 1, ignoring: skip) { continue }
                return k
            }
            return nil
        }
        func swap(_ from: Int, _ to: Int, movedNote: String, standIn: PlannedWorkout) {
            var moved = plan[idx[from]]
            moved.date = plan[idx[to]].date
            moved.note = movedNote
            plan[idx[to]] = moved
            plan[idx[from]] = standIn
        }
        let why = a.recoveryNote.map { $0.replacingOccurrences(of: "Your body isn't fully recovered: ", with: "").trimmingCharacters(in: .punctuationCharacters) }
            ?? (a.form.map { "fatigue is high (form \(Int($0.rounded())))" } ?? "you're carrying fatigue")

        // 1. Missed hard sessions from the last few days: reschedule if there's room.
        for k in 0..<todayPos {
            let w = plan[idx[k]]
            guard w.kind.isQuality, w.kind != .race, w.missHandled != true, w.date >= cal.date(byAdding: .day, value: -3, to: today)!,
                  completedRun(for: w, model: model) == nil else { continue }
            let todayOK = !a.isFatigued && completedRun(for: plan[idx[todayPos]], model: model) == nil
            if let s = slot(from: todayOK ? todayPos : todayPos + 1, within: 5, leaving: k) {
                var standIn = plan[idx[s]]
                standIn.date = w.date
                standIn.note = "\(w.title) moved to \(weekday(plan[idx[s]].date))."
                standIn.missHandled = true
                swap(k, s, movedNote: "Moved from \(weekday(w.date)), when it was missed.", standIn: standIn)
            } else {
                plan[idx[k]].missHandled = true
                plan[idx[k]].note = "Missed. Not rescheduled — there's no room this week without stacking hard days."
            }
        }

        // 2. Today: don't do a hard session while fatigued.
        let t = plan[idx[todayPos]]
        if cal.isDate(t.date, inSameDayAs: today), completedRun(for: t, model: model) == nil, a.isFatigued {
            let veryTired = a.status == .veryTired
            if t.kind.isQuality && t.kind != .race {
                if let s = slot(from: todayPos + 1, within: 5, leaving: todayPos) {
                    var standIn = easyStandIn(for: plan[idx[s]], plan: plan, week: idx[todayPos].0, veryTired: veryTired, date: t.date)
                    standIn.note = "Swapped with \(weekday(plan[idx[s]].date))'s \(t.title.lowercased()) because \(why)."
                    swap(todayPos, s, movedNote: "Moved from \(weekday(t.date)) because \(why).", standIn: standIn)
                } else {
                    var standIn = easyStandIn(for: t, plan: plan, week: idx[todayPos].0, veryTired: veryTired, date: t.date)
                    standIn.note = "Replaced \(t.title.lowercased()) because \(why). Skipped this week to protect recovery."
                    plan[idx[todayPos]] = standIn
                }
            } else if veryTired, t.kind.isEasy, t.kind != .recovery, t.kind != .rideRecovery, t.note == nil {
                var lighter = easyStandIn(for: t, plan: plan, week: idx[todayPos].0, veryTired: true, date: t.date)
                if !t.isRide { lighter = build(.recovery, distance: min(lighter.distance, 6500), paces: paces(plan, week: idx[todayPos].0), goalSpeed: nil, date: t.date) }
                lighter.note = "Cut to a recovery \(t.isRide ? "ride" : "run") because \(why). Skipping it entirely is fine too."
                plan[idx[todayPos]] = lighter
            } else if t.kind == .long, veryTired, t.note == nil {
                var shorter = build(.long, distance: t.distance * 0.7, paces: paces(plan, week: idx[todayPos].0), goalSpeed: nil, date: t.date)
                shorter.note = "Shortened by 30% because \(why)."
                plan[idx[todayPos]] = shorter
            }
        }

        guard plan != original else { return nil }
        for wi in plan.weeks.indices {
            plan.weeks[wi].targetDistance = plan.weeks[wi].workouts.reduce(0) { $0 + ($1.isRide ? ($1.duration ?? 0) : $1.distance) }
        }
        return plan
    }
}

extension AppModel {
    /// Re-times attempt plans and adapts the active plan to today's readiness. Safe to call often.
    func adaptPlan() {
        guard let plan = user.plan, !plan.isFinished, phase == .loaded || !activities.isEmpty else { return }
        let a = Coach.assess(self)
        var p = plan
        if p.planKind == .attempt, p.autoTiming == true { p = Coach.retimeAttempt(p, a: a, model: self) }
        if let adapted = Coach.adapt(p, a: a, model: self) { p = adapted }
        if p != plan {
            user.plan = p
            WatchWorkouts.planChanged(self)
        }
    }
}
