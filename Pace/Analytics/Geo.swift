import Foundation
import CoreLocation
import MapKit

enum Geo {
    static let earthRadius = 6_371_000.0

    /// Haversine distance in meters.
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * atan2(sqrt(a), sqrt(1 - a))
    }

    /// Fast equirectangular distance, accurate for short spans.
    @inline(__always)
    static func fastDistance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let x = (lon2 - lon1) * .pi / 180 * cos((lat1 + lat2) / 2 * .pi / 180)
        let y = (lat2 - lat1) * .pi / 180
        return sqrt(x * x + y * y) * earthRadius
    }

    /// Douglas–Peucker simplification with tolerance in meters.
    static func simplify<P>(_ pts: [P], epsilon: Double, lat: (P) -> Double, lon: (P) -> Double) -> [P] {
        guard pts.count > 2 else { return pts }
        let lat0 = lat(pts[0]) * .pi / 180
        let mLat = 111_320.0, mLon = 111_320.0 * cos(lat0)
        let xs = pts.map { lon($0) * mLon }
        let ys = pts.map { lat($0) * mLat }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true
        keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        while let seg = stack.popLast() {
            let (s, e) = seg
            guard e > s + 1 else { continue }
            let dx = xs[e] - xs[s], dy = ys[e] - ys[s]
            let len2 = dx * dx + dy * dy
            var maxD = 0.0, idx = s
            for i in (s + 1)..<e {
                let d: Double
                if len2 == 0 {
                    d = hypot(xs[i] - xs[s], ys[i] - ys[s])
                } else {
                    let u = max(0, min(1, ((xs[i] - xs[s]) * dx + (ys[i] - ys[s]) * dy) / len2))
                    d = hypot(xs[i] - (xs[s] + u * dx), ys[i] - (ys[s] + u * dy))
                }
                if d > maxD { maxD = d; idx = i }
            }
            if maxD > epsilon {
                keep[idx] = true
                stack.append((s, idx))
                stack.append((idx, e))
            }
        }
        return pts.indices.filter { keep[$0] }.map { pts[$0] }
    }

    /// Region fitting all coordinates with padding, optionally matched to an aspect ratio (width/height).
    static func region(for coords: [CLLocationCoordinate2D], padding: Double = 1.3, aspect: Double? = nil) -> MKCoordinateRegion {
        guard let first = coords.first else {
            return MKCoordinateRegion(center: .init(latitude: 0, longitude: 0), span: .init(latitudeDelta: 1, longitudeDelta: 1))
        }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        var latSpan = max((maxLat - minLat) * padding, 0.004)
        var lonSpan = max((maxLon - minLon) * padding, 0.004)
        if let aspect {
            let cosLat = cos(center.latitude * .pi / 180)
            let widthM = lonSpan * cosLat, heightM = latSpan
            if widthM / heightM < aspect {
                lonSpan = heightM * aspect / cosLat
            } else {
                latSpan = widthM / aspect
            }
        }
        return MKCoordinateRegion(center: center, span: .init(latitudeDelta: latSpan, longitudeDelta: lonSpan))
    }

    /// Resamples a track to points spaced at most `spacing` meters apart (linear interpolation).
    static func densify(_ track: [TrackPoint], spacing: Double) -> [TrackPoint] {
        guard track.count > 1 else { return track }
        var out: [TrackPoint] = [track[0]]
        out.reserveCapacity(track.count * 2)
        for i in 1..<track.count {
            let a = track[i - 1], b = track[i]
            let gap = fastDistance(a.lat, a.lon, b.lat, b.lon)
            if gap > spacing {
                let n = Int(gap / spacing)
                for k in 1...n {
                    let f = Double(k) / Double(n + 1)
                    out.append(TrackPoint(lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f,
                                          t: a.t + (b.t - a.t) * f, d: a.d + (b.d - a.d) * f))
                }
            }
            out.append(b)
        }
        return out
    }

    /// Point at a given fraction of a track's distance.
    static func point(on track: [TrackPoint], atDistance target: Double) -> TrackPoint? {
        guard let first = track.first, let last = track.last else { return nil }
        if target <= first.d { return first }
        if target >= last.d { return last }
        var lo = 0, hi = track.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if track[mid].d < target { lo = mid } else { hi = mid }
        }
        let a = track[lo], b = track[hi]
        let f = b.d == a.d ? 0 : (target - a.d) / (b.d - a.d)
        return TrackPoint(lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f,
                          t: a.t + (b.t - a.t) * f, d: target)
    }
}
