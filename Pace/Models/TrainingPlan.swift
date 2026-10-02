import SwiftUI

enum WorkoutKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case rest, recovery, easy, strides, long, progression, tempo, threshold, intervals, hills, racePace, race

    var id: String { rawValue }

    var name: String {
        switch self {
        case .rest: "Rest Day"
        case .recovery: "Recovery Run"
        case .easy: "Easy Run"
        case .strides: "Easy + Strides"
        case .long: "Long Run"
        case .progression: "Progression Run"
        case .tempo: "Tempo Run"
        case .threshold: "Threshold Intervals"
        case .intervals: "VO₂max Intervals"
        case .hills: "Hill Repeats"
        case .racePace: "Race-Pace Workout"
        case .race: "Race Day"
        }
    }

    var symbol: String {
        switch self {
        case .rest: "bed.double.fill"
        case .recovery: "leaf.fill"
        case .easy: "figure.run"
        case .strides: "hare.fill"
        case .long: "road.lanes"
        case .progression: "chart.line.uptrend.xyaxis"
        case .tempo: "speedometer"
        case .threshold: "gauge.with.dots.needle.67percent"
        case .intervals: "stopwatch.fill"
        case .hills: "mountain.2.fill"
        case .racePace: "flag.fill"
        case .race: "flag.checkered"
        }
    }

    var color: Color {
        switch self {
        case .rest: .gray
        case .recovery: .mint
        case .easy, .strides: .green
        case .long: .blue
        case .progression: .teal
        case .tempo, .threshold: .orange
        case .intervals, .hills: .red
        case .racePace: .purple
        case .race: .yellow
        }
    }

    var isQuality: Bool { [.tempo, .threshold, .intervals, .hills, .racePace, .progression, .race].contains(self) }

    /// Kinds the user can pick for a one-off run.
    static let selectable: [WorkoutKind] = [.recovery, .easy, .strides, .long, .progression, .tempo, .threshold, .intervals, .hills]
}

enum StepKind: String, Codable, Hashable {
    case warmup, run, work, cooldown
}

struct WorkoutStep: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: StepKind
    var label: String
    /// Meters of one repetition (or the whole step).
    var distance: Double?
    /// Seconds of one repetition when the step is time-based.
    var duration: Double?
    var repeats: Int = 1
    /// Target speed range (m/s).
    var fast: Double?
    var slow: Double?
    var recoveryText: String?
    /// Heart-rate zone hint, 1–5.
    var zone: Int?
}

struct PlannedWorkout: Codable, Hashable, Identifiable {
    var id = UUID()
    var date: Date
    var kind: WorkoutKind
    var title: String
    var purpose: String
    var distance: Double
    var steps: [WorkoutStep]
    /// Main target speed range (m/s).
    var fast: Double?
    var slow: Double?
}

enum PlanPhase: String, Codable, Hashable {
    case base, build, peak, taper, race

    var name: String {
        switch self {
        case .base: "Base"
        case .build: "Build"
        case .peak: "Peak"
        case .taper: "Taper"
        case .race: "Race Week"
        }
    }

    var color: Color {
        switch self {
        case .base: .green
        case .build: .orange
        case .peak: .red
        case .taper: .blue
        case .race: .purple
        }
    }

    var focus: String {
        switch self {
        case .base: "Build aerobic volume and consistency with mostly easy running."
        case .build: "Add structured speed and threshold work while volume keeps growing."
        case .peak: "Race-specific sessions at goal pace and your biggest long runs."
        case .taper: "Cut volume, keep some intensity, and arrive fresh."
        case .race: "Stay loose, sleep well, and race."
        }
    }
}

struct PlanWeek: Codable, Hashable, Identifiable {
    var index: Int
    var phase: PlanPhase
    var start: Date
    var targetDistance: Double
    var isCutback: Bool
    var workouts: [PlannedWorkout]
    var id: Int { index }
}

enum PlanGoalKind: String, Codable, CaseIterable, Identifiable {
    case finish, current, pr, custom
    var id: String { rawValue }
    var name: String {
        switch self {
        case .finish: "Just Finish"
        case .current: "Race My Fitness"
        case .pr: "Beat My PR"
        case .custom: "Custom Time"
        }
    }
    var detail: String {
        switch self {
        case .finish: "Build up safely and get to the start line healthy."
        case .current: "Target the time your current fitness predicts."
        case .pr: "Go faster than your best effort at this distance."
        case .custom: "Pick your own finish time."
        }
    }
}

struct PlanGoal: Codable, Hashable {
    var distance: Double
    var distanceName: String
    var kind: PlanGoalKind
    /// Seconds; nil for "just finish".
    var targetTime: Double?
}

struct TrainingPlan: Codable, Hashable, Identifiable {
    var id = UUID()
    var goal: PlanGoal
    var createdAt: Date
    var startDate: Date
    var raceDate: Date
    var runsPerWeek: Int
    /// Calendar weekday (1 = Sunday) for the long run.
    var longRunWeekday: Int
    var startVDOT: Double
    var targetVDOT: Double
    var startWeekly: Double
    var peakWeekly: Double
    var weeks: [PlanWeek]

    var allWorkouts: [PlannedWorkout] { weeks.flatMap(\.workouts) }

    func week(containing date: Date) -> PlanWeek? {
        let cal = Calendar.current
        return weeks.first { w in
            guard let end = cal.date(byAdding: .day, value: 7, to: w.start) else { return false }
            return date >= w.start && date < end
        }
    }

    func workout(on date: Date) -> PlannedWorkout? {
        let cal = Calendar.current
        return allWorkouts.first { cal.isDate($0.date, inSameDayAs: date) }
    }

    var isFinished: Bool { Date() > Calendar.current.date(byAdding: .day, value: 1, to: raceDate) ?? raceDate }
}

/// Race distances a plan can target.
struct RaceDistance: Identifiable, Hashable {
    let id: String
    let name: String
    let meters: Double
    let effortID: String?

    static let all: [RaceDistance] = [
        .init(id: "5k", name: "5K", meters: 5000, effortID: "5k"),
        .init(id: "10k", name: "10K", meters: 10000, effortID: "10k"),
        .init(id: "half", name: "Half Marathon", meters: 21097.5, effortID: "half"),
        .init(id: "marathon", name: "Marathon", meters: 42195, effortID: "marathon"),
    ]
}
