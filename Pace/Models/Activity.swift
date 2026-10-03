import Foundation
import CoreLocation

/// Lightweight description of a workout, cheap to load for the whole history.
struct ActivitySummary: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var sport: Sport
    var isIndoor: Bool
    var start: Date
    var end: Date
    /// Active time, excluding pauses.
    var movingTime: TimeInterval
    /// Meters; 0 when the workout has no distance.
    var distance: Double
    var energy: Double?
    var elevationGain: Double?
    var avgHR: Double?
    var maxHR: Double?
    var avgPower: Double?
    var avgCadence: Double?
    /// Celsius.
    var temperature: Double?
    /// Percent 0–100.
    var humidity: Double?
    var sourceName: String

    var elapsedTime: TimeInterval { end.timeIntervalSince(start) }
    var avgSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }
    var hasDistance: Bool { distance > 10 }

    var defaultTitle: String {
        let hour = Calendar.current.component(.hour, from: start)
        let part: String = switch hour {
        case 4..<11: "Morning"
        case 11..<14: "Lunch"
        case 14..<18: "Afternoon"
        case 18..<22: "Evening"
        default: "Night"
        }
        return "\(part) \(isIndoor && sport.tracksDistance ? "Indoor " : "")\(sport.name)"
    }
}

struct TimedValue: Codable, Hashable, Sendable {
    /// Seconds since the activity started.
    var t: Double
    var v: Double
}

struct RoutePoint: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double
    var alt: Double
    var t: Double
    /// Cumulative distance in meters at this point.
    var d: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct Lap: Codable, Hashable, Sendable {
    var start: Double
    var end: Double
    var duration: Double { end - start }
}

/// Full time series for one activity, loaded on demand.
struct ActivityDetail: Codable, Sendable {
    var route: [RoutePoint] = []
    /// Cumulative distance (m) over time.
    var distance: [TimedValue] = []
    var heartRate: [TimedValue] = []
    /// Steps/min (foot) or rpm (ride).
    var cadence: [TimedValue] = []
    var power: [TimedValue] = []
    /// Derived smoothed speed in m/s.
    var speed: [TimedValue] = []
    var strideLength: [TimedValue] = []
    /// Centimeters.
    var verticalOscillation: [TimedValue] = []
    /// Milliseconds.
    var groundContactTime: [TimedValue] = []
    var laps: [Lap] = []
    var pauses: [Lap] = []

    var hasRoute: Bool { route.count > 1 }

    /// Fills in derived series (route distances, speed) after raw loading.
    func finalized() -> ActivityDetail {
        var d = self
        if d.distance.count < 2, d.route.count > 1 {
            var cum = 0.0
            var series = [TimedValue(t: d.route[0].t, v: 0)]
            for i in 1..<d.route.count {
                let a = d.route[i - 1], b = d.route[i]
                cum += Geo.distance(a.lat, a.lon, b.lat, b.lon)
                series.append(TimedValue(t: b.t, v: cum))
            }
            d.distance = series
        }
        if d.distance.count > 1 {
            for i in d.route.indices {
                d.route[i].d = SeriesMath.value(d.distance, at: d.route[i].t) ?? 0
            }
            d.speed = SeriesMath.speed(fromCumulative: d.distance, window: 20)
        }
        return d
    }
}

/// Results computed once per activity and cached on disk.
struct ActivityAnalysis: Codable, Sendable {
    static let currentVersion = 4

    /// Oldest analysis version still valid for an activity. Bump only for the kinds of activity a change affects,
    /// so app updates never force a re-scan of the whole history.
    static func requiredVersion(for a: ActivitySummary) -> Int {
        if a.sport.usesPace && a.isIndoor { return 3 } // v3: treadmill distance reconstruction
        return 2
    }

    func isCurrent(for a: ActivitySummary) -> Bool {
        guard version >= Self.requiredVersion(for: a) else { return false }
        // Builds before v4 could save a workout while Health was locked, with nothing read: re-read those once.
        // (Checked once only: some workouts, e.g. summaries synced from other apps, genuinely have no samples.)
        if version < 4, a.avgHR != nil, hrHistogram.isEmpty, track.isEmpty { return false }
        // They could also analyze a just-finished outdoor workout before the Watch had synced its GPS route.
        if version < 4, track.isEmpty, a.sport.tracksDistance, !a.isIndoor, a.distance > 300 { return false }
        return true
    }

    var version: Int = currentVersion
    var id: UUID
    /// bpm → seconds spent at that heart rate.
    var hrHistogram: [Int: Double] = [:]
    /// Effort id → fastest seconds.
    var bestEfforts: [String: Double] = [:]
    /// Duration (s) → best average watts.
    var powerCurve: [Int: Double] = [:]
    /// Simplified GPS track for maps, matching and segments.
    var track: [TrackPoint] = []
    var elevationGain: Double?
    var maxSpeed: Double?
}

struct TrackPoint: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double
    var t: Double
    var d: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct DatedValue: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var value: Double
    var id: Date { date }
}

struct HealthTrends: Codable, Sendable {
    var vo2Max: [DatedValue] = []
    var restingHR: [DatedValue] = []
    var hrv: [DatedValue] = []
    var weight: [DatedValue] = []
    /// Hours asleep per night, dated by the morning you woke up.
    var sleep: [DatedValue] = []
    var birthDate: Date?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vo2Max = (try? c.decodeIfPresent([DatedValue].self, forKey: .vo2Max)) ?? []
        restingHR = (try? c.decodeIfPresent([DatedValue].self, forKey: .restingHR)) ?? []
        hrv = (try? c.decodeIfPresent([DatedValue].self, forKey: .hrv)) ?? []
        weight = (try? c.decodeIfPresent([DatedValue].self, forKey: .weight)) ?? []
        sleep = (try? c.decodeIfPresent([DatedValue].self, forKey: .sleep)) ?? []
        birthDate = try? c.decodeIfPresent(Date.self, forKey: .birthDate)
    }
}
