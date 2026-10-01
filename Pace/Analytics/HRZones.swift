import SwiftUI

struct HRZones {
    var max: Double
    var rest: Double
    var method: ZoneMethod

    static let fractions = [0.6, 0.7, 0.8, 0.9]
    static let names = ["Recovery", "Endurance", "Tempo", "Threshold", "Anaerobic"]
    static let colors: [Color] = [
        Color(red: 0.55, green: 0.62, blue: 0.72),
        Color(red: 0.20, green: 0.70, blue: 0.45),
        Color(red: 1.00, green: 0.78, blue: 0.10),
        Color(red: 1.00, green: 0.50, blue: 0.10),
        Color(red: 0.92, green: 0.20, blue: 0.22),
    ]

    /// Upper bpm bound of zones 1–4 (zone 5 is open-ended).
    var upperBounds: [Double] {
        Self.fractions.map { f in
            switch method {
            case .percentMax: f * max
            case .heartRateReserve: rest + f * (max - rest)
            }
        }
    }

    func zone(for bpm: Double) -> Int {
        upperBounds.firstIndex { bpm < $0 } ?? 4
    }

    func range(of zone: Int) -> (Int, Int?) {
        let b = upperBounds
        let lo = zone == 0 ? 0 : Int(b[zone - 1].rounded())
        let hi = zone < 4 ? Int(b[zone].rounded()) - 1 : nil
        return (lo, hi)
    }

    func seconds(histogram: [Int: Double]) -> [Double] {
        var out = [Double](repeating: 0, count: 5)
        for (bpm, secs) in histogram { out[zone(for: Double(bpm))] += secs }
        return out
    }

    /// Banister TRIMP — the basis of Relative Effort.
    func trimp(histogram: [Int: Double]) -> Double {
        let reserve = Swift.max(1, max - rest)
        var total = 0.0
        for (bpm, secs) in histogram {
            let hrr = Swift.min(1.1, Swift.max(0, (Double(bpm) - rest) / reserve))
            total += secs / 60 * hrr * 0.64 * exp(1.92 * hrr)
        }
        return total
    }
}

enum EffortLevel {
    static func label(_ v: Double) -> String {
        switch v {
        case ..<25: "Easy"
        case ..<75: "Moderate"
        case ..<150: "Hard"
        case ..<250: "Very Hard"
        default: "Epic"
        }
    }

    static func color(_ v: Double) -> Color {
        switch v {
        case ..<25: HRZones.colors[1]
        case ..<75: HRZones.colors[2]
        case ..<150: HRZones.colors[3]
        default: HRZones.colors[4]
        }
    }
}
