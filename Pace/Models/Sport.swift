import SwiftUI
import HealthKit

enum Sport: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case run, walk, hike, ride, swim, row, elliptical, strength, hiit, yoga, ski, other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .run: "Run"
        case .walk: "Walk"
        case .hike: "Hike"
        case .ride: "Ride"
        case .swim: "Swim"
        case .row: "Row"
        case .elliptical: "Elliptical"
        case .strength: "Strength"
        case .hiit: "HIIT"
        case .yoga: "Yoga"
        case .ski: "Ski"
        case .other: "Workout"
        }
    }

    var plural: String {
        switch self {
        case .run: "Runs"
        case .walk: "Walks"
        case .hike: "Hikes"
        case .ride: "Rides"
        case .swim: "Swims"
        case .row: "Rows"
        case .other: "Workouts"
        default: name
        }
    }

    var symbol: String {
        switch self {
        case .run: "figure.run"
        case .walk: "figure.walk"
        case .hike: "figure.hiking"
        case .ride: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .row: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .strength: "figure.strengthtraining.traditional"
        case .hiit: "figure.highintensity.intervaltraining"
        case .yoga: "figure.yoga"
        case .ski: "figure.skiing.downhill"
        case .other: "figure.mixed.cardio"
        }
    }

    var color: Color {
        switch self {
        case .run: Color(red: 1.0, green: 0.34, blue: 0.0)
        case .walk: .green
        case .hike: .brown
        case .ride: .blue
        case .swim: .cyan
        case .row: .teal
        case .elliptical: .mint
        case .strength: .purple
        case .hiit: .pink
        case .yoga: .indigo
        case .ski: .cyan
        case .other: .gray
        }
    }

    /// Foot sports are shown as pace (min/km); everything else as speed.
    var usesPace: Bool { self == .run || self == .walk || self == .hike }

    var tracksDistance: Bool {
        switch self {
        case .run, .walk, .hike, .ride, .swim, .row, .ski: true
        default: false
        }
    }

    init(_ type: HKWorkoutActivityType) {
        switch type {
        case .running: self = .run
        case .walking: self = .walk
        case .hiking: self = .hike
        case .cycling, .handCycling: self = .ride
        case .swimming: self = .swim
        case .rowing, .paddleSports: self = .row
        case .elliptical, .stairClimbing, .stairs: self = .elliptical
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: self = .strength
        case .highIntensityIntervalTraining, .crossTraining, .mixedCardio: self = .hiit
        case .yoga, .pilates, .flexibility, .mindAndBody, .cooldown: self = .yoga
        case .downhillSkiing, .snowboarding, .crossCountrySkiing: self = .ski
        default: self = .other
        }
    }
}
