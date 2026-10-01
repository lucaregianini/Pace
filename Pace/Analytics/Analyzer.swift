import Foundation

struct Split: Identifiable, Hashable {
    let index: Int
    let distance: Double
    let duration: Double
    let elevationChange: Double?
    let avgHR: Double?
    let avgCadence: Double?
    let gapSpeed: Double?
    var id: Int { index }
    var speed: Double { duration > 0 ? distance / duration : 0 }
}

enum Analyzer {
    /// Heavy per-activity analysis, run once and cached.
    static func analyze(id: UUID, sport: Sport, summaryElevation: Double?, detail: ActivityDetail) -> ActivityAnalysis {
        var a = ActivityAnalysis(id: id)

        let hr = detail.heartRate
        for i in hr.indices where hr[i].v > 30 {
            let dt = i + 1 < hr.count ? hr[i + 1].t - hr[i].t : 5
            a.hrHistogram[Int(hr[i].v.rounded()), default: 0] += min(max(dt, 0), 10)
        }

        for def in Efforts.definitions(for: sport) {
            if let secs = SeriesMath.bestEffort(detail.distance, meters: def.meters) {
                a.bestEfforts[def.id] = secs
            }
        }

        if !detail.power.isEmpty {
            for dur in Efforts.powerDurations {
                if let w = SeriesMath.bestAverage(detail.power, duration: dur) { a.powerCurve[dur] = w }
            }
        }

        if detail.route.count > 1 {
            let simplified = Geo.simplify(detail.route, epsilon: 4, lat: \.lat, lon: \.lon)
            a.track = simplified.map { TrackPoint(lat: $0.lat, lon: $0.lon, t: $0.t, d: $0.d) }
        }

        if let e = summaryElevation {
            a.elevationGain = e
        } else if detail.route.count > 10 {
            a.elevationGain = SeriesMath.elevationGain(detail.route.map(\.alt))
        }

        // Max speed over a ~10 s window to suppress GPS spikes.
        a.maxSpeed = SeriesMath.smoothed(detail.speed, window: 10).map(\.v).max()
        return a
    }

    static func altitudeSeries(_ detail: ActivityDetail) -> [TimedValue] {
        detail.route.map { TimedValue(t: $0.t, v: $0.alt) }
    }

    /// Seconds paused within [from, to].
    static func pausedTime(_ detail: ActivityDetail, from: Double, to: Double) -> Double {
        detail.pauses.reduce(0) { acc, p in acc + max(0, min(to, p.end) - max(from, p.start)) }
    }

    static func splits(_ detail: ActivityDetail, unit: Double) -> [Split] {
        guard let first = detail.distance.first, let total = detail.distance.last?.v, total > 100 else { return [] }
        var bounds: [Double] = []
        var b = unit
        while b <= total { bounds.append(b); b += unit }
        if total - (bounds.last ?? 0) > unit * 0.05 { bounds.append(total) }

        let alt = altitudeSeries(detail)
        var out: [Split] = []
        var prevD = first.v, prevT = first.t
        for (i, bd) in bounds.enumerated() {
            guard let t = SeriesMath.time(detail.distance, reaching: bd) else { break }
            let duration = max(1, t - prevT - pausedTime(detail, from: prevT, to: t))
            let dist = bd - prevD
            var elev: Double?
            if alt.count > 1, let a0 = SeriesMath.value(alt, at: prevT), let a1 = SeriesMath.value(alt, at: t) {
                elev = a1 - a0
            }
            var gap: Double?
            if let elev, dist > 0 {
                gap = dist / duration * RunningCalc.gapFactor(grade: elev / dist)
            }
            out.append(Split(index: i + 1, distance: dist, duration: duration, elevationChange: elev,
                             avgHR: SeriesMath.average(detail.heartRate, from: prevT, to: t),
                             avgCadence: SeriesMath.average(detail.cadence, from: prevT, to: t),
                             gapSpeed: gap))
            prevD = bd
            prevT = t
        }
        return out
    }

    static func laps(_ detail: ActivityDetail) -> [Split] {
        guard detail.laps.count > 1 else { return [] }
        let alt = altitudeSeries(detail)
        return detail.laps.enumerated().map { i, lap in
            let d0 = SeriesMath.value(detail.distance, at: lap.start) ?? 0
            let d1 = SeriesMath.value(detail.distance, at: lap.end) ?? 0
            var elev: Double?
            if alt.count > 1, let a0 = SeriesMath.value(alt, at: lap.start), let a1 = SeriesMath.value(alt, at: lap.end) {
                elev = a1 - a0
            }
            return Split(index: i + 1, distance: d1 - d0,
                         duration: max(1, lap.duration - pausedTime(detail, from: lap.start, to: lap.end)),
                         elevationChange: elev,
                         avgHR: SeriesMath.average(detail.heartRate, from: lap.start, to: lap.end),
                         avgCadence: SeriesMath.average(detail.cadence, from: lap.start, to: lap.end),
                         gapSpeed: nil)
        }
    }

    /// Average grade-adjusted speed for the whole activity.
    static func gapSpeed(_ detail: ActivityDetail, unit: Double) -> Double? {
        let s = splits(detail, unit: unit).filter { $0.gapSpeed != nil }
        let dist = s.reduce(0) { $0 + $1.distance }
        let gapTime = s.reduce(0) { $0 + $1.distance / max(0.1, $1.gapSpeed ?? 0.1) }
        return gapTime > 0 && dist > 0 ? dist / gapTime : nil
    }
}
