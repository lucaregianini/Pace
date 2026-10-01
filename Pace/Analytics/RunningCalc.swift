import Foundation

/// Jack Daniels' VDOT model, race prediction, training paces and grade-adjusted pace.
enum RunningCalc {
    static func vdot(distance: Double, time: Double) -> Double {
        let minutes = time / 60
        guard minutes > 0 else { return 0 }
        let v = distance / minutes
        let vo2 = -4.60 + 0.182258 * v + 0.000104 * v * v
        let pct = 0.8 + 0.1894393 * exp(-0.012778 * minutes) + 0.2989558 * exp(-0.1932605 * minutes)
        return vo2 / pct
    }

    /// Race time (s) for a distance given a VDOT, by bisection.
    static func predictTime(distance: Double, vdot target: Double) -> Double {
        var lo = distance / 10, hi = distance / 0.8
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if vdot(distance: distance, time: mid) > target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    /// Running velocity (m/s) that demands a given VO2 (ml/kg/min).
    static func velocity(atVO2 vo2: Double) -> Double {
        let a = 0.000104, b = 0.182258, c = -4.60 - vo2
        let vMin = (-b + sqrt(b * b - 4 * a * c)) / (2 * a)
        return vMin / 60
    }

    struct TrainingPace: Identifiable {
        let name: String
        let detail: String
        let fast: Double // m/s
        let slow: Double // m/s
        var id: String { name }
    }

    static func trainingPaces(vdot: Double) -> [TrainingPace] {
        func v(_ f: Double) -> Double { velocity(atVO2: vdot * f) }
        return [
            .init(name: "Easy", detail: "Base mileage, recovery, long runs", fast: v(0.74), slow: v(0.62)),
            .init(name: "Marathon", detail: "Goal marathon effort", fast: v(0.84), slow: v(0.79)),
            .init(name: "Threshold", detail: "Comfortably hard, ~1 hour race effort", fast: v(0.88), slow: v(0.86)),
            .init(name: "Interval", detail: "3–5 min reps at VO₂max", fast: v(0.99), slow: v(0.96)),
            .init(name: "Repetition", detail: "Short fast reps, full recovery", fast: v(1.08), slow: v(1.04)),
        ]
    }

    /// Minetti energy cost of running on a grade (J/kg/m).
    static func cost(grade: Double) -> Double {
        let i = max(-0.3, min(0.35, grade))
        return 155.4 * pow(i, 5) - 30.4 * pow(i, 4) - 43.3 * pow(i, 3) + 46.3 * i * i + 19.5 * i + 3.6
    }

    /// Multiply actual speed by this to get the equivalent flat speed.
    static func gapFactor(grade: Double) -> Double {
        // Blend toward 1 so steep downhills aren't over-rewarded (closer to observed data than raw Minetti).
        let raw = cost(grade: grade) / 3.6
        return grade < 0 ? 1 + (raw - 1) * 0.6 : raw
    }
}
