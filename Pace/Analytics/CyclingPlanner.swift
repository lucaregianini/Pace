import Foundation

/// FTP Builder: a periodized cycling block (endurance → sweet spot → threshold/VO₂max) with FTP tests at both ends.
extension Coach {
    struct RideRequest {
        var weeks: Int
        var ridesPerWeek: Int
        var longRideWeekday: Int
        var startDate: Date
        var ftp: Double?
        var testFirst: Bool
    }

    @MainActor
    static func recentRideHours(_ model: AppModel, now: Date = Date()) -> Double {
        let rides = model.activities.filter { $0.sport == .ride && $0.start > now.addingTimeInterval(-28 * 86400) }
        return rides.reduce(0) { $0 + $1.movingTime } / 3600 / 4
    }

    @MainActor
    static func generateCycling(_ r: RideRequest, model: AppModel) -> TrainingPlan {
        let cal = Calendar.current
        let N = max(4, r.weeks)
        let firstWeek = planWeekStart(for: r.startDate, longRunWeekday: r.longRideWeekday)
        let startDay = cal.startOfDay(for: r.startDate)
        let current = recentRideHours(model)
        let startHours = max(Double(r.ridesPerWeek) * 0.9, current > 0 ? current : 4)
        let peakHours = min(startHours * 1.35, startHours + 3)
        let targetFTP = r.ftp.map { ($0 * (1 + min(0.08, 0.01 * Double(N)))).rounded() }

        let offsets: [Int: WorkoutKind] = switch r.ridesPerWeek {
        case ...3: [2: .sweetSpot, 4: .rideThreshold]
        case 4: [2: .sweetSpot, 3: .rideEndurance, 5: .rideThreshold]
        default: [1: .rideRecovery, 2: .sweetSpot, 3: .rideEndurance, 5: .rideThreshold]
        }
        let baseWeeks = max(1, Int((Double(N - 1) * 0.35).rounded())), buildWeeks = max(1, Int((Double(N - 1) * 0.35).rounded()))

        var weeks: [PlanWeek] = []
        for i in 0..<N {
            let weekStart = cal.date(byAdding: .day, value: 7 * i, to: firstWeek)!
            let isLast = i == N - 1
            let phase: PlanPhase = isLast ? .taper : i < baseWeeks ? .base : i < baseWeeks + buildWeeks ? .build : .peak
            let cutback = !isLast && i % 4 == 3
            var hours = startHours + (peakHours - startHours) * Double(i) / Double(max(1, N - 2))
            if cutback { hours *= 0.65 }
            if isLast { hours = startHours * 0.6 }
            let ftp = r.ftp.map { f in (f + ((targetFTP ?? f) - f) * Double(i) / Double(max(1, N - 1))).rounded() }
            let q = min(90, max(60, hours * 60 * 0.2))
            let long = min(240, max(75, hours * 60 * 0.35))
            let qualityCount = offsets.values.filter { $0 == .sweetSpot || $0 == .rideThreshold }.count
            let endurance = max(45, (hours * 60 - long - q * Double(qualityCount) - (offsets.values.contains(.rideRecovery) ? 40 : 0))
                / Double(max(1, offsets.values.filter { $0 == .rideEndurance }.count)))

            func q1() -> WorkoutKind { phase == .base ? .rideTempo : phase == .build ? .sweetSpot : .rideThreshold }
            func q2() -> WorkoutKind { phase == .base ? .sweetSpot : phase == .build ? .rideThreshold : .rideVO2 }

            var workouts: [PlannedWorkout] = []
            var testedThisWeek = false
            for dayOffset in 0..<7 {
                let date = cal.date(byAdding: .day, value: dayOffset, to: weekStart)!
                guard date >= startDay else { continue }
                let rel = (cal.component(.weekday, from: date) - r.longRideWeekday + 7) % 7
                var w: PlannedWorkout
                if rel == 0 {
                    w = isLast ? buildRide(.ftpTest, minutes: 60, ftp: ftp, date: date)
                        : buildRide(.rideEndurance, minutes: long, ftp: ftp, date: date)
                    if !isLast { w.title = "Long Endurance Ride" }
                } else if let slot = offsets[rel] {
                    switch slot {
                    case .sweetSpot:
                        if i == 0 && r.testFirst && !testedThisWeek {
                            w = buildRide(.ftpTest, minutes: 60, ftp: ftp, date: date); testedThisWeek = true
                        } else {
                            w = buildRide(cutback || isLast ? .rideEndurance : q1(), minutes: cutback || isLast ? q * 0.8 : q, ftp: ftp, date: date)
                        }
                    case .rideThreshold:
                        w = buildRide(cutback ? .rideEndurance : isLast ? .rideTempo : q2(), minutes: cutback ? q * 0.8 : isLast ? 50 : q, ftp: ftp, date: date)
                    case .rideRecovery: w = buildRide(.rideRecovery, minutes: 40, ftp: ftp, date: date)
                    default: w = buildRide(.rideEndurance, minutes: isLast ? endurance * 0.6 : endurance, ftp: ftp, date: date)
                    }
                } else {
                    w = build(.rest, distance: 0, paces: TrainingPaces(vdot: 40), goalSpeed: nil, date: date)
                }
                workouts.append(w)
            }
            weeks.append(PlanWeek(index: i, phase: phase, start: weekStart,
                                  targetDistance: workouts.reduce(0) { $0 + ($1.duration ?? 0) }, isCutback: cutback, workouts: workouts))
        }
        let end = weeks.last?.workouts.last?.date ?? cal.date(byAdding: .day, value: 7 * N - 1, to: firstWeek)!
        var plan = TrainingPlan(goal: PlanGoal(distance: 0, distanceName: "FTP", kind: .custom, targetTime: nil),
                                createdAt: Date(), startDate: startDay, raceDate: end, runsPerWeek: r.ridesPerWeek,
                                longRunWeekday: r.longRideWeekday, startVDOT: 0, targetVDOT: 0,
                                startWeekly: startHours * 3600, peakWeekly: weeks.map(\.targetDistance).max() ?? 0, weeks: weeks)
        plan.kind = .cycling
        plan.startFTP = r.ftp
        plan.targetFTP = targetFTP
        return plan
    }
}
