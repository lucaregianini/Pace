import Foundation

/// One point of a run resampled along distance, carrying every metric at that spot.
struct RunSample: Identifiable, Sendable {
    let id: Int
    /// Distance from start (m).
    let x: Double
    let t: Double
    var lat: Double?
    var lon: Double?
    var speed: Double?
    var hr: Double?
    var alt: Double?
    var grade: Double?
    var cadence: Double?
    var power: Double?
    var stride: Double?
    var vo: Double?
    var gct: Double?
}

struct RunSplit: Identifiable, Sendable {
    let index: Int
    let distance: Double
    let duration: Double
    let gapSpeed: Double?
    let avgHR: Double?
    let maxHR: Double?
    let elevUp: Double
    let elevDown: Double
    let cadence: Double?
    let stride: Double?
    let power: Double?
    var id: Int { index }
    var speed: Double { duration > 0 ? distance / duration : 0 }
}

struct RunInterval: Identifiable, Sendable {
    let id: Int
    let isWork: Bool
    let startT: Double
    let endT: Double
    let distance: Double
    let avgHR: Double?
    let maxHR: Double?
    var duration: Double { endT - startT }
    var speed: Double { duration > 0 ? distance / duration : 0 }
}

struct Climb: Identifiable, Sendable {
    let id: Int
    let startX: Double
    let endX: Double
    let gain: Double
    let startT: Double
    let endT: Double
    var distance: Double { endX - startX }
    var grade: Double { distance > 0 ? gain / distance : 0 }
    var duration: Double { endT - startT }
    /// Vertical ascent rate, m/h.
    var vam: Double { duration > 0 ? gain / duration * 3600 : 0 }
}

struct FormMetric: Identifiable, Sendable {
    let id: String
    let name: String
    let value: Double
    let unit: String
    let decimals: Int
    /// Four ascending boundaries splitting five quality bands.
    let bands: [Double]
    let higherIsBetter: Bool
    let explanation: String

    /// 0 = needs work … 4 = elite.
    var level: Int {
        let idx = bands.firstIndex { value < $0 } ?? 4
        return higherIsBetter ? idx : 4 - idx
    }

    static let levelNames = ["Needs Work", "Fair", "Good", "Very Good", "Elite"]
}

struct RunAnalysisData: Sendable {
    var samples: [RunSample] = []
    var splits: [RunSplit] = []
    var intervals: [RunInterval] = []
    var climbs: [Climb] = []
    var form: [FormMetric] = []
    var avgStride: Double?
    var avgPower: Double?
    var normalizedPower: Double?
    var maxPower: Double?
    var efficiencyFactor: Double?
    var decoupling: Double?
    /// (t, efficiency relative to first half, %).
    var efficiencyTrend: [TimedValue] = []
    /// Seconds-per-unit bucket → seconds spent.
    var paceHistogram: [(Double, Double)] = []
    var runVDOT: Double?
    var bestEffortVDOT: Double?
    var totalDescent: Double = 0
}

enum RunAnalysis {
    static func analyze(_ d: ActivityDetail, summary: ActivitySummary, bestEfforts: [String: Double], unit: Double, weightKg: Double) -> RunAnalysisData {
        var r = RunAnalysisData()
        r.samples = samples(d)
        r.splits = splits(d, samples: r.samples, unit: unit)
        r.intervals = intervals(d)
        r.climbs = climbs(r.samples)
        r.totalDescent = descent(r.samples)

        let cadence = d.cadence.filter { $0.v > 60 }
        let stride = d.strideLength.filter { $0.v > 0.2 }
        let vo = d.verticalOscillation.filter { $0.v > 1 }
        let gct = d.groundContactTime.filter { $0.v > 80 }
        r.avgStride = SeriesMath.mean(stride)
        if r.avgStride == nil, let c = SeriesMath.mean(cadence), c > 0, summary.movingTime > 0 {
            r.avgStride = summary.avgSpeed / (c / 60)
        }

        var form: [FormMetric] = []
        if let c = SeriesMath.mean(cadence) {
            form.append(FormMetric(id: "cadence", name: "Cadence", value: c, unit: "spm", decimals: 0,
                                   bands: [153, 164, 174, 183], higherIsBetter: true,
                                   explanation: "Steps per minute. Higher cadence usually means shorter, lighter strides and less braking."))
        }
        if let g = SeriesMath.mean(gct) {
            form.append(FormMetric(id: "gct", name: "Ground Contact", value: g, unit: "ms", decimals: 0,
                                   bands: [208, 241, 273, 305], higherIsBetter: false,
                                   explanation: "Time each foot spends on the ground. Shorter contact is more elastic and efficient."))
        }
        if let v = SeriesMath.mean(vo) {
            form.append(FormMetric(id: "vo", name: "Vertical Oscillation", value: v, unit: "cm", decimals: 1,
                                   bands: [6.7, 8.4, 10.1, 11.8], higherIsBetter: false,
                                   explanation: "How much you bounce with each step. Less bounce means more energy goes forward."))
            if let s = r.avgStride, s > 0 {
                form.append(FormMetric(id: "vr", name: "Vertical Ratio", value: v / (s * 100) * 100, unit: "%", decimals: 1,
                                       bands: [6.1, 7.5, 8.7, 10.1], higherIsBetter: false,
                                       explanation: "Bounce divided by stride length — the best single measure of running economy from your watch."))
            }
        }
        r.form = form

        if !d.power.isEmpty {
            r.avgPower = SeriesMath.mean(d.power)
            r.maxPower = SeriesMath.smoothed(d.power, window: 5).map(\.v).max()
            let rolling = SeriesMath.smoothed(d.power, window: 30).map(\.v)
            if !rolling.isEmpty {
                r.normalizedPower = pow(rolling.reduce(0) { $0 + pow($1, 4) } / Double(rolling.count), 0.25)
            }
        }

        if let hr = summary.avgHR, hr > 0, summary.movingTime > 0 {
            r.efficiencyFactor = summary.avgSpeed * 60 / hr
        }
        (r.decoupling, r.efficiencyTrend) = decoupling(d, duration: summary.movingTime)
        r.paceHistogram = paceHistogram(d, unit: unit)

        if summary.distance > 1500 {
            r.runVDOT = RunningCalc.vdot(distance: summary.distance, time: summary.movingTime)
        }
        r.bestEffortVDOT = Efforts.running.filter { $0.meters >= 1609 }.compactMap { def in
            bestEfforts[def.id].map { RunningCalc.vdot(distance: def.meters, time: $0) }
        }.max()
        return r
    }

    // MARK: Resampling

    static func samples(_ d: ActivityDetail, maxPoints: Int = 420) -> [RunSample] {
        guard let total = d.distance.last?.v, total > 200 else { return [] }
        let step = max(10, total / Double(maxPoints))
        let speed = SeriesMath.smoothed(d.speed, window: 15)
        let hr = SeriesMath.smoothed(d.heartRate, window: 6)
        let alt = SeriesMath.smoothed(Analyzer.altitudeSeries(d), window: 20)
        let cad = SeriesMath.smoothed(d.cadence.filter { $0.v > 60 }, window: 20)
        let pow = SeriesMath.smoothed(d.power, window: 15)
        let stride = SeriesMath.smoothed(d.strideLength.filter { $0.v > 0.2 }, window: 30)
        let vo = SeriesMath.smoothed(d.verticalOscillation.filter { $0.v > 1 }, window: 30)
        let gct = SeriesMath.smoothed(d.groundContactTime.filter { $0.v > 80 }, window: 30)
        func val(_ s: [TimedValue], _ t: Double) -> Double? { s.isEmpty ? nil : SeriesMath.value(s, at: t) }

        var out: [RunSample] = []
        var x = 0.0, i = 0
        while x <= total {
            guard let t = SeriesMath.time(d.distance, reaching: x) else { break }
            var s = RunSample(id: i, x: x, t: t)
            s.speed = val(speed, t)
            s.hr = val(hr, t)
            s.alt = val(alt, t)
            s.cadence = val(cad, t)
            s.power = val(pow, t)
            s.stride = val(stride, t)
            s.vo = val(vo, t)
            s.gct = val(gct, t)
            if let p = routePosition(d.route, at: t) { s.lat = p.0; s.lon = p.1 }
            out.append(s)
            x += step
            i += 1
        }
        // Grade over a ~100 m window.
        let w = max(1, Int((50 / step).rounded()))
        for k in out.indices {
            let lo = max(0, k - w), hi = min(out.count - 1, k + w)
            if let a0 = out[lo].alt, let a1 = out[hi].alt, out[hi].x > out[lo].x {
                out[k].grade = max(-0.4, min(0.4, (a1 - a0) / (out[hi].x - out[lo].x)))
            }
        }
        return out
    }

    static func routePosition(_ route: [RoutePoint], at t: Double) -> (Double, Double)? {
        guard let first = route.first, let last = route.last else { return nil }
        if t <= first.t { return (first.lat, first.lon) }
        if t >= last.t { return (last.lat, last.lon) }
        var lo = 0, hi = route.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if route[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = route[lo], b = route[hi]
        let f = b.t == a.t ? 0 : (t - a.t) / (b.t - a.t)
        return (a.lat + (b.lat - a.lat) * f, a.lon + (b.lon - a.lon) * f)
    }

    // MARK: Splits

    static func splits(_ d: ActivityDetail, samples: [RunSample], unit: Double) -> [RunSplit] {
        let base = Analyzer.splits(d, unit: unit)
        var prevT = d.distance.first?.t ?? 0
        var prevX = 0.0
        return base.map { s in
            let endT = prevT + s.duration + Analyzer.pausedTime(d, from: prevT, to: prevT + s.duration)
            let endX = prevX + s.distance
            let inSplit = samples.filter { $0.x >= prevX && $0.x <= endX }
            let alts = inSplit.compactMap(\.alt)
            let up = SeriesMath.elevationGain(alts, threshold: 1.5)
            let down = SeriesMath.elevationGain(alts.map { -$0 }, threshold: 1.5)
            let hrs = d.heartRate.filter { $0.t >= prevT && $0.t <= endT }.map(\.v)
            let split = RunSplit(
                index: s.index, distance: s.distance, duration: s.duration, gapSpeed: s.gapSpeed,
                avgHR: s.avgHR, maxHR: hrs.max(), elevUp: up, elevDown: down,
                cadence: SeriesMath.average(d.cadence.filter { $0.v > 60 }, from: prevT, to: endT),
                stride: SeriesMath.average(d.strideLength, from: prevT, to: endT),
                power: SeriesMath.average(d.power, from: prevT, to: endT)
            )
            prevT = endT
            prevX = endX
            return split
        }
    }

    // MARK: Intervals

    static func intervals(_ d: ActivityDetail) -> [RunInterval] {
        let sp = SeriesMath.smoothed(d.speed, window: 12).filter { $0.v > 0.3 }
        guard sp.count > 30 else { return [] }
        let vals = sp.map(\.v)
        guard let lo = SeriesMath.percentile(vals, 0.2), let hi = SeriesMath.percentile(vals, 0.85),
              lo > 0, hi / lo > 1.2 else { return [] }
        let threshold = (lo + hi) / 2

        var segments: [(Double, Double)] = []
        var start: Double?
        for p in sp {
            if p.v >= threshold {
                if start == nil { start = p.t }
            } else if let s = start {
                segments.append((s, p.t))
                start = nil
            }
        }
        if let s = start, let last = sp.last { segments.append((s, last.t)) }
        var merged: [(Double, Double)] = []
        for s in segments {
            if let last = merged.last, s.0 - last.1 < 12 {
                merged[merged.count - 1].1 = s.1
            } else {
                merged.append(s)
            }
        }
        let work = merged.filter { $0.1 - $0.0 >= 30 }
        guard work.count >= 2 else { return [] }

        func make(_ id: Int, _ s: Double, _ e: Double, work: Bool) -> RunInterval {
            let dist = (SeriesMath.value(d.distance, at: e) ?? 0) - (SeriesMath.value(d.distance, at: s) ?? 0)
            let hrs = d.heartRate.filter { $0.t >= s && $0.t <= e }.map(\.v)
            return RunInterval(id: id, isWork: work, startT: s, endT: e, distance: dist,
                               avgHR: hrs.isEmpty ? nil : hrs.reduce(0, +) / Double(hrs.count), maxHR: hrs.max())
        }
        var out: [RunInterval] = []
        for (k, w) in work.enumerated() {
            if k > 0 { out.append(make(out.count, work[k - 1].1, w.0, work: false)) }
            out.append(make(out.count, w.0, w.1, work: true))
        }
        return out
    }

    // MARK: Climbs

    static func climbs(_ samples: [RunSample]) -> [Climb] {
        let pts = samples.compactMap { s in s.alt.map { (x: s.x, alt: $0, t: s.t) } }
        guard pts.count > 5 else { return [] }
        var out: [Climb] = []
        var startIdx = 0, maxIdx = 0
        for i in 1..<pts.count {
            if pts[i].alt > pts[maxIdx].alt { maxIdx = i }
            if maxIdx == startIdx && pts[i].alt <= pts[startIdx].alt {
                startIdx = i
                maxIdx = i
                continue
            }
            if pts[maxIdx].alt - pts[i].alt > 6 || i == pts.count - 1 {
                let gain = pts[maxIdx].alt - pts[startIdx].alt
                let dist = pts[maxIdx].x - pts[startIdx].x
                if gain >= 12, dist >= 150, gain / dist >= 0.025 {
                    out.append(Climb(id: out.count, startX: pts[startIdx].x, endX: pts[maxIdx].x, gain: gain,
                                     startT: pts[startIdx].t, endT: pts[maxIdx].t))
                }
                startIdx = i
                maxIdx = i
            }
        }
        return out
    }

    static func descent(_ samples: [RunSample]) -> Double {
        SeriesMath.elevationGain(samples.compactMap(\.alt).map { -$0 }, threshold: 2)
    }

    // MARK: Efficiency

    /// Pa:HR decoupling (%), and rolling efficiency normalized to the first half (100 = same).
    static func decoupling(_ d: ActivityDetail, duration: Double) -> (Double?, [TimedValue]) {
        guard duration > 900, d.heartRate.count > 20, d.speed.count > 20 else { return (nil, []) }
        func ratio(_ a: Double, _ b: Double) -> Double? {
            guard let s = SeriesMath.average(d.speed, from: a, to: b),
                  let h = SeriesMath.average(d.heartRate, from: a, to: b), h > 40 else { return nil }
            return s / h
        }
        let warm = min(300, duration * 0.1)
        let mid = (warm + duration) / 2
        guard let r1 = ratio(warm, mid), let r2 = ratio(mid, duration), r1 > 0 else { return (nil, []) }
        var trend: [TimedValue] = []
        var t = warm
        let window = max(180, duration / 25)
        while t + window <= duration {
            if let r = ratio(t, t + window) { trend.append(TimedValue(t: t + window / 2, v: r / r1 * 100)) }
            t += window / 3
        }
        return ((r1 - r2) / r1 * 100, trend)
    }

    static func paceHistogram(_ d: ActivityDetail, unit: Double) -> [(Double, Double)] {
        let sp = SeriesMath.smoothed(d.speed, window: 10)
        let paces = sp.filter { $0.v > 1 }.map { unit / $0.v }
        guard let lo = SeriesMath.percentile(paces, 0.02), let hi = SeriesMath.percentile(paces, 0.98), hi > lo else { return [] }
        let width = max(5, ((hi - lo) / 14 / 5).rounded() * 5)
        let start = (lo / width).rounded(.down) * width
        var buckets: [Double: Double] = [:]
        for i in sp.indices where sp[i].v > 1 {
            let p = unit / sp[i].v
            guard p >= lo, p <= hi else { continue }
            let dt = i + 1 < sp.count ? min(10, sp[i + 1].t - sp[i].t) : 2
            let key = start + ((p - start) / width).rounded(.down) * width
            buckets[key, default: 0] += dt
        }
        return buckets.sorted { $0.key < $1.key }
    }

    /// Rough Firstbeat-style training effect (0–5) from load relative to current fitness.
    static func trainingEffect(trimp: Double, fitness: Double) -> Double {
        let base = max(fitness, 30)
        return min(5, max(0, 5 * (1 - exp(-trimp / (base * 1.6)))))
    }

    static func trainingEffectLabel(_ te: Double) -> String {
        switch te {
        case ..<1: "No Effect"
        case ..<2: "Minor"
        case ..<3: "Maintaining"
        case ..<4: "Improving"
        case ..<5: "Highly Improving"
        default: "Overreaching"
        }
    }
}
