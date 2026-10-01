import SwiftUI

/// Unit-aware formatting. Injected through the environment.
struct Fmt {
    var units: UnitSystem

    var isMetric: Bool { units == .metric }
    var distUnit: Double { isMetric ? 1000 : 1609.344 }
    var distLabel: String { isMetric ? "km" : "mi" }
    var elevLabel: String { isMetric ? "m" : "ft" }
    var speedLabel: String { isMetric ? "km/h" : "mph" }

    func distance(_ m: Double, decimals: Int = 2) -> String {
        String(format: "%.\(decimals)f", m / distUnit)
    }

    func distanceWithUnit(_ m: Double, decimals: Int = 2) -> String {
        "\(distance(m, decimals: decimals)) \(distLabel)"
    }

    /// Short distance for small values like stride or splits ("400 m", "0.25 mi").
    func shortDistance(_ m: Double) -> String {
        if isMetric { return m < 1000 ? "\(Int(m.rounded())) m" : distanceWithUnit(m) }
        return m < 402 ? "\(Int((m * 1.09361).rounded())) yd" : distanceWithUnit(m)
    }

    func elevationValue(_ m: Double) -> Double { isMetric ? m : m * 3.28084 }

    func elevation(_ m: Double) -> String { "\(Int(elevationValue(m).rounded()))" }

    func elevationWithUnit(_ m: Double) -> String { "\(elevation(m)) \(elevLabel)" }

    func duration(_ s: TimeInterval) -> String {
        let total = Int(s.rounded())
        let h = total / 3600, m = (total % 3600) / 60, sec = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    func durationShort(_ s: TimeInterval) -> String {
        let total = Int(s.rounded())
        let h = total / 3600, m = (total % 3600) / 60
        return h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m)m"
    }

    func hours(_ s: TimeInterval) -> String {
        let h = s / 3600
        return h >= 10 ? "\(Int(h.rounded()))h" : String(format: "%.1fh", h)
    }

    func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "–" }
        let total = Int(seconds.rounded())
        if total >= 3600 { return duration(Double(total)) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Seconds per distance unit for a speed.
    func secondsPerUnit(_ speed: Double) -> Double { speed > 0.05 ? distUnit / speed : .infinity }

    func pace(_ speed: Double) -> String { mmss(secondsPerUnit(speed)) }

    func speedValue(_ mps: Double) -> Double { mps * 3600 / distUnit }

    func speed(_ mps: Double) -> String { String(format: "%.1f", speedValue(mps)) }

    func swimPace(_ speed: Double) -> String {
        mmss(speed > 0 ? (isMetric ? 100 : 91.44) / speed : .infinity)
    }

    /// Value + unit appropriate to the sport (pace for foot, /100 for swim, speed otherwise).
    func paceOrSpeed(_ mps: Double, sport: Sport) -> (String, String) {
        if sport.usesPace { return (pace(mps), "/\(distLabel)") }
        if sport == .swim { return (swimPace(mps), isMetric ? "/100m" : "/100yd") }
        return (speed(mps), speedLabel)
    }

    func paceOrSpeedLabel(_ sport: Sport) -> String { sport.usesPace || sport == .swim ? "Pace" : "Speed" }

    func temperature(_ c: Double) -> String {
        isMetric ? "\(Int(c.rounded()))°C" : "\(Int((c * 9 / 5 + 32).rounded()))°F"
    }

    func goalValue(_ v: Double, metric: GoalMetric) -> String {
        switch metric {
        case .distance: distanceWithUnit(v, decimals: v / distUnit >= 100 ? 0 : 1)
        case .time: durationShort(v)
        case .elevation: elevationWithUnit(v)
        case .count: "\(Int(v))"
        }
    }
}

extension EnvironmentValues {
    @Entry var fmt = Fmt(units: .metric)
}

extension Date {
    var relativeDay: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return "Today at \(formatted(date: .omitted, time: .shortened))" }
        if cal.isDateInYesterday(self) { return "Yesterday at \(formatted(date: .omitted, time: .shortened))" }
        if let days = cal.dateComponents([.day], from: self, to: Date()).day, days < 6 {
            return "\(formatted(.dateTime.weekday(.wide))) at \(formatted(date: .omitted, time: .shortened))"
        }
        return formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
    }
}
