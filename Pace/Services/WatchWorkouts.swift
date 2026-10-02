import Foundation
import HealthKit
import WorkoutKit

/// Sends planned workouts to the Workout app on Apple Watch as guided custom workouts, with pace or power
/// alerts for every step. They appear under the scheduled workouts for that day.
enum WatchWorkouts {
    static var isSupported: Bool { WorkoutScheduler.isSupported }

    enum SendError: LocalizedError {
        case notSupported, notAuthorized, restDay
        var errorDescription: String? {
            switch self {
            case .notSupported: "Sending workouts needs an Apple Watch paired with this iPhone."
            case .notAuthorized: "Allow Pace to send workouts to Apple Watch in Settings › Privacy & Security › Health."
            case .restDay: "Rest days don't need a workout."
            }
        }
    }

    static func authorize() async throws {
        guard isSupported else { throw SendError.notSupported }
        let scheduler = WorkoutScheduler.shared
        var state = await scheduler.authorizationState
        if state != .authorized { state = await scheduler.requestAuthorization() }
        guard state == .authorized else { throw SendError.notAuthorized }
    }

    /// Schedules one workout for its day (today's workouts are scheduled for now).
    static func send(_ w: PlannedWorkout) async throws {
        guard let custom = customWorkout(w) else { throw SendError.restDay }
        try await authorize()
        try await WorkoutScheduler.shared.schedule(WorkoutPlan(.custom(custom), id: w.id), at: components(for: w.date))
    }

    /// Replaces everything Pace scheduled with the plan's next 7 days. Returns how many were sent.
    @discardableResult
    static func syncUpcoming(_ plan: TrainingPlan) async throws -> Int {
        try await authorize()
        let scheduler = WorkoutScheduler.shared
        await scheduler.removeAllWorkouts()
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 7, to: today)!
        var count = 0
        for w in plan.allWorkouts where w.date >= today && w.date < end && w.kind != .rest {
            guard let custom = customWorkout(w) else { continue }
            try await scheduler.schedule(WorkoutPlan(.custom(custom), id: w.id), at: components(for: w.date))
            count += 1
        }
        return count
    }

    /// Called whenever the plan changes; keeps the Watch in sync if the user turned that on.
    @MainActor
    static func planChanged(_ model: AppModel) {
        guard model.user.watchAutoSync, let plan = model.user.plan, isSupported else { return }
        Task { try? await syncUpcoming(plan) }
    }

    private static func components(for date: Date) -> DateComponents {
        let cal = Calendar.current
        let target = cal.isDateInToday(date) ? Date().addingTimeInterval(120) : cal.date(bySettingHour: 7, minute: 0, second: 0, of: date) ?? date
        return cal.dateComponents([.year, .month, .day, .hour, .minute], from: target)
    }

    // MARK: Conversion

    static func customWorkout(_ w: PlannedWorkout) -> CustomWorkout? {
        guard w.kind != .rest else { return nil }
        let activity: HKWorkoutActivityType = w.isRide ? .cycling : .running
        var warmup: WorkoutKit.WorkoutStep?
        var cooldown: WorkoutKit.WorkoutStep?
        var blocks: [IntervalBlock] = []
        let steps = w.steps.isEmpty
            ? [WorkoutStep(kind: .run, label: w.title, distance: w.isRide ? nil : w.distance, duration: w.duration, fast: w.fast, slow: w.slow)]
            : w.steps
        for (i, s) in steps.enumerated() {
            let step = watchStep(s, ride: w.isRide)
            if s.kind == .warmup && i == 0 && s.repeats == 1 { warmup = step; continue }
            if s.kind == .cooldown && i == steps.count - 1 { cooldown = step; continue }
            var interval = [IntervalStep(.work, step: step)]
            if s.repeats > 1 {
                let goal: WorkoutGoal = if let m = s.recoveryMeters { .distance(m, .meters) }
                    else { .time(s.recoverySeconds ?? 90, .seconds) }
                interval.append(IntervalStep(.recovery, step: WorkoutKit.WorkoutStep(goal: goal, displayName: s.recoveryText ?? "Recover")))
            }
            blocks.append(IntervalBlock(steps: interval, iterations: max(1, s.repeats)))
        }
        if blocks.isEmpty, let only = warmup ?? cooldown {
            blocks = [IntervalBlock(steps: [IntervalStep(.work, step: only)], iterations: 1)]
            warmup = nil; cooldown = nil
        }
        return CustomWorkout(activity: activity, location: .outdoor, displayName: w.title,
                             warmup: warmup, blocks: blocks, cooldown: cooldown)
    }

    private static func watchStep(_ s: WorkoutStep, ride: Bool) -> WorkoutKit.WorkoutStep {
        let goal: WorkoutGoal = if let d = s.distance { .distance(d, .meters) }
            else if let t = s.duration { .time(t, .seconds) }
            else { .open }
        var alert: (any WorkoutAlert)?
        if ride, let lo = s.powerLow, let hi = s.powerHigh {
            alert = PowerRangeAlert(target: Measurement(value: lo, unit: UnitPower.watts)...Measurement(value: hi, unit: UnitPower.watts), metric: .current)
        } else if !ride, let fast = s.fast, let slow = s.slow, fast > slow {
            alert = SpeedRangeAlert(target: Measurement(value: slow, unit: UnitSpeed.metersPerSecond)...Measurement(value: fast, unit: UnitSpeed.metersPerSecond),
                                    metric: .current)
        } else if let z = s.zone {
            alert = HeartRateZoneAlert(zone: z)
        }
        return WorkoutKit.WorkoutStep(goal: goal, alert: alert, displayName: s.label)
    }
}
