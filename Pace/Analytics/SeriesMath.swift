import Foundation

/// Numeric helpers over time series sorted by `t`.
enum SeriesMath {
    static func value(_ s: [TimedValue], at t: Double) -> Double? {
        guard let first = s.first, let last = s.last else { return nil }
        if t <= first.t { return first.v }
        if t >= last.t { return last.v }
        var lo = 0, hi = s.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if s[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = s[lo], b = s[hi]
        let f = b.t == a.t ? 0 : (t - a.t) / (b.t - a.t)
        return a.v + (b.v - a.v) * f
    }

    /// For a non-decreasing series (cumulative distance): time when `target` is reached.
    static func time(_ s: [TimedValue], reaching target: Double) -> Double? {
        guard let first = s.first, let last = s.last, target <= last.v else { return nil }
        if target <= first.v { return first.t }
        var lo = 0, hi = s.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if s[mid].v < target { lo = mid } else { hi = mid }
        }
        let a = s[lo], b = s[hi]
        let f = b.v == a.v ? 0 : (target - a.v) / (b.v - a.v)
        return a.t + (b.t - a.t) * f
    }

    static func lowerIndex(_ s: [TimedValue], t: Double) -> Int {
        var lo = 0, hi = s.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if s[mid].t < t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    static func average(_ s: [TimedValue], from: Double, to: Double) -> Double? {
        var i = lowerIndex(s, t: from)
        var sum = 0.0, n = 0
        while i < s.count, s[i].t <= to {
            sum += s[i].v
            n += 1
            i += 1
        }
        return n > 0 ? sum / Double(n) : nil
    }

    static func mean(_ s: [TimedValue]) -> Double? {
        s.isEmpty ? nil : s.reduce(0) { $0 + $1.v } / Double(s.count)
    }

    /// Centered moving average with a time window in seconds.
    static func smoothed(_ s: [TimedValue], window: Double) -> [TimedValue] {
        guard s.count > 2 else { return s }
        var out = [TimedValue]()
        out.reserveCapacity(s.count)
        var lo = 0, hi = 0, sum = 0.0
        for i in 0..<s.count {
            while hi < s.count, s[hi].t <= s[i].t + window / 2 { sum += s[hi].v; hi += 1 }
            while lo < hi, s[lo].t < s[i].t - window / 2 { sum -= s[lo].v; lo += 1 }
            out.append(TimedValue(t: s[i].t, v: sum / Double(max(1, hi - lo))))
        }
        return out
    }

    /// Speed (m/s) from cumulative distance using a centered window.
    static func speed(fromCumulative s: [TimedValue], window: Double) -> [TimedValue] {
        guard s.count > 2 else { return [] }
        var out = [TimedValue]()
        out.reserveCapacity(s.count)
        var lo = 0, hi = 0
        var lastT = -Double.infinity
        for i in 0..<s.count {
            if s[i].t - lastT < 2 { continue }
            lastT = s[i].t
            while hi < s.count - 1, s[hi].t < s[i].t + window / 2 { hi += 1 }
            while lo < i, s[lo].t < s[i].t - window / 2 { lo += 1 }
            let dt = s[hi].t - s[lo].t
            guard dt > 0 else { continue }
            out.append(TimedValue(t: s[i].t, v: max(0, (s[hi].v - s[lo].v) / dt)))
        }
        return out
    }

    /// Reduce to at most `maxPoints` by bucket-averaging.
    static func downsample(_ s: [TimedValue], maxPoints: Int) -> [TimedValue] {
        guard s.count > maxPoints, maxPoints > 0 else { return s }
        let bucket = Double(s.count) / Double(maxPoints)
        var out = [TimedValue]()
        out.reserveCapacity(maxPoints)
        for b in 0..<maxPoints {
            let lo = Int(Double(b) * bucket), hi = min(s.count, Int(Double(b + 1) * bucket))
            guard hi > lo else { continue }
            var st = 0.0, sv = 0.0
            for i in lo..<hi { st += s[i].t; sv += s[i].v }
            out.append(TimedValue(t: st / Double(hi - lo), v: sv / Double(hi - lo)))
        }
        return out
    }

    /// Fastest time (s) to cover `meters` anywhere in a cumulative-distance series.
    static func bestEffort(_ dist: [TimedValue], meters: Double) -> Double? {
        guard let last = dist.last, dist.count > 1, last.v >= meters else { return nil }
        var best = Double.infinity
        var j = 1
        for i in 0..<dist.count {
            let target = dist[i].v + meters
            if target > last.v { break }
            if j <= i { j = i + 1 }
            while j < dist.count, dist[j].v < target { j += 1 }
            guard j < dist.count else { break }
            let a = dist[j - 1], b = dist[j]
            let f = b.v > a.v ? (target - a.v) / (b.v - a.v) : 0
            let tEnd = a.t + (b.t - a.t) * f
            best = min(best, tEnd - dist[i].t)
        }
        return best.isFinite && best > 0 ? best : nil
    }

    /// Highest average value sustained for `duration` seconds (step-hold resampled at 1 Hz).
    static func bestAverage(_ s: [TimedValue], duration: Int) -> Double? {
        guard let first = s.first, let last = s.last, last.t - first.t >= Double(duration) else { return nil }
        let n = Int(last.t - first.t) + 1
        var prefix = [Double](repeating: 0, count: n + 1)
        var k = 0
        for i in 0..<n {
            let t = first.t + Double(i)
            while k + 1 < s.count, s[k + 1].t <= t { k += 1 }
            let v = t - s[k].t > 15 ? 0 : s[k].v
            prefix[i + 1] = prefix[i] + v
        }
        var best = 0.0
        for i in 0...(n - duration) {
            best = max(best, (prefix[i + duration] - prefix[i]) / Double(duration))
        }
        return best > 0 ? best : nil
    }

    /// Total climb with smoothing and a hysteresis threshold to ignore GPS/baro noise.
    static func elevationGain(_ altitudes: [Double], threshold: Double = 2.5) -> Double {
        guard altitudes.count > 2 else { return 0 }
        let w = 5
        var smooth = [Double]()
        smooth.reserveCapacity(altitudes.count)
        for i in altitudes.indices {
            let lo = max(0, i - w), hi = min(altitudes.count - 1, i + w)
            var sum = 0.0
            for k in lo...hi { sum += altitudes[k] }
            smooth.append(sum / Double(hi - lo + 1))
        }
        var gain = 0.0
        var ref = smooth[0]
        for a in smooth {
            if a > ref + threshold { gain += a - ref; ref = a }
            else if a < ref { ref = a }
        }
        return gain
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let idx = Int((Double(sorted.count - 1) * p).rounded())
        return sorted[max(0, min(sorted.count - 1, idx))]
    }
}
