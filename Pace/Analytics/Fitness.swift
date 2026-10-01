import SwiftUI

struct FitnessPoint: Identifiable, Hashable {
    let date: Date
    let fitness: Double
    let fatigue: Double
    let load: Double
    var form: Double { fitness - fatigue }
    var id: Date { date }
}

/// Impulse–response (Banister / Performance Management) model: Fitness = 42-day load average, Fatigue = 7-day.
enum FitnessModel {
    static func compute(dailyLoads: [Date: Double], through end: Date = Date()) -> [FitnessPoint] {
        let cal = Calendar.current
        guard let firstDay = dailyLoads.keys.min() else { return [] }
        let endDay = cal.startOfDay(for: end)
        let kFit = 1 - exp(-1.0 / 42), kFat = 1 - exp(-1.0 / 7)
        var fit = 0.0, fat = 0.0
        var out: [FitnessPoint] = []
        var day = firstDay
        while day <= endDay {
            let load = dailyLoads[day] ?? 0
            fit += (load - fit) * kFit
            fat += (load - fat) * kFat
            out.append(FitnessPoint(date: day, fitness: fit, fatigue: fat, load: load))
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out
    }
}

struct TrainingStatus {
    let title: String
    let message: String
    let color: Color
    let symbol: String

    init(point: FitnessPoint?) {
        guard let p = point, p.fitness >= 3 else {
            title = "Building Baseline"
            message = "Log a few weeks of workouts with heart rate to unlock your training status."
            color = .gray
            symbol = "hourglass"
            return
        }
        let ratio = p.fitness > 0 ? p.fatigue / p.fitness : 1
        switch p.form {
        case 15...:
            title = "Fresh"; color = .blue; symbol = "battery.100"
            message = "You're well rested. A great window for a race or a hard session."
        case -5..<15:
            if ratio < 0.8 {
                title = "Detraining"; color = .gray; symbol = "arrow.down.right"
                message = "Recent load is well below your norm. Fitness will slowly decline."
            } else {
                title = "Maintaining"; color = .green; symbol = "equal.circle"
                message = "Load is in balance with your fitness. Add volume or intensity to build."
            }
        case -25 ..< -5:
            title = "Productive"; color = .orange; symbol = "arrow.up.right"
            message = "You're building fitness. Keep recovery days easy to absorb the work."
        default:
            title = "Overreaching"; color = .red; symbol = "exclamationmark.triangle"
            message = "Fatigue is high relative to fitness. Prioritize sleep and easy days."
        }
    }
}
