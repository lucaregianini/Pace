import Foundation

/// Groups activities that follow the same route (Strava's "Matched Activities").
enum RouteMatcher {
    struct Candidate {
        let id: UUID
        let sport: Sport
        let distance: Double
        let track: [TrackPoint]
    }

    static func resample(_ track: [TrackPoint], count: Int) -> [TrackPoint] {
        guard let last = track.last, last.d > 0 else { return [] }
        return (0..<count).compactMap { Geo.point(on: track, atDistance: last.d * Double($0) / Double(count - 1)) }
    }

    static func groups(_ items: [Candidate]) -> [UUID: [UUID]] {
        let usable = items.filter { $0.track.count > 3 && $0.distance > 500 }
        let samples = usable.map { resample($0.track, count: 20) }
        var parent = Array(usable.indices)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in usable.indices {
            guard samples[i].count == 20 else { continue }
            for j in (i + 1)..<usable.count {
                let a = usable[i], b = usable[j]
                guard a.sport == b.sport, samples[j].count == 20 else { continue }
                guard abs(a.distance - b.distance) / max(a.distance, b.distance) < 0.07 else { continue }
                let sa = samples[i], sb = samples[j]
                guard Geo.fastDistance(sa[0].lat, sa[0].lon, sb[0].lat, sb[0].lon) < 250,
                      Geo.fastDistance(sa[19].lat, sa[19].lon, sb[19].lat, sb[19].lon) < 250 else { continue }
                var total = 0.0
                for k in 0..<20 { total += Geo.fastDistance(sa[k].lat, sa[k].lon, sb[k].lat, sb[k].lon) }
                if total / 20 < 110 { parent[find(i)] = find(j) }
            }
        }
        var clusters: [Int: [UUID]] = [:]
        for i in usable.indices { clusters[find(i), default: []].append(usable[i].id) }
        var out: [UUID: [UUID]] = [:]
        for members in clusters.values where members.count > 1 {
            for m in members { out[m] = members }
        }
        return out
    }
}

struct SegmentEffort: Identifiable, Hashable {
    let segmentID: UUID
    let activityID: UUID
    let date: Date
    let elapsed: Double
    let startT: Double
    var id: String { "\(activityID)-\(Int(startT))" }
}

/// Finds every pass over a user-defined segment within a GPS track.
enum SegmentMatcher {
    static let radius = 30.0

    static func track(for segment: Segment) -> [TrackPoint] {
        var d = 0.0
        var out: [TrackPoint] = []
        for (i, p) in segment.points.enumerated() {
            if i > 0 {
                let q = segment.points[i - 1]
                d += Geo.distance(q.lat, q.lon, p.lat, p.lon)
            }
            out.append(TrackPoint(lat: p.lat, lon: p.lon, t: 0, d: d))
        }
        return out
    }

    /// Returns (startT, endT) for each match.
    static func matches(segment: Segment, segmentTrack: [TrackPoint], activityTrack: [TrackPoint]) -> [(Double, Double)] {
        guard let s0 = segmentTrack.first, let sN = segmentTrack.last, activityTrack.count > 1 else { return [] }
        let length = max(sN.d, 1)

        // Cheap bounding-box rejection.
        var minLat = 90.0, maxLat = -90.0, minLon = 180.0, maxLon = -180.0
        for p in activityTrack {
            minLat = min(minLat, p.lat); maxLat = max(maxLat, p.lat)
            minLon = min(minLon, p.lon); maxLon = max(maxLon, p.lon)
        }
        let pad = 0.001
        guard s0.lat > minLat - pad, s0.lat < maxLat + pad, s0.lon > minLon - pad, s0.lon < maxLon + pad,
              sN.lat > minLat - pad, sN.lat < maxLat + pad, sN.lon > minLon - pad, sN.lon < maxLon + pad else { return [] }

        let pts = Geo.densify(activityTrack, spacing: 8)
        let checkpoints = (1...5).compactMap { Geo.point(on: segmentTrack, atDistance: length * Double($0) / 6) }
        func near(_ p: TrackPoint, _ q: TrackPoint, _ r: Double) -> Bool {
            Geo.fastDistance(p.lat, p.lon, q.lat, q.lon) < r
        }

        var results: [(Double, Double)] = []
        var i = 0
        while i < pts.count {
            guard near(pts[i], s0, radius) else { i += 1; continue }
            // Closest point within this approach to the start.
            var bestI = i
            var bestD = Geo.fastDistance(pts[i].lat, pts[i].lon, s0.lat, s0.lon)
            var k = i + 1
            while k < pts.count, near(pts[k], s0, radius) {
                let d = Geo.fastDistance(pts[k].lat, pts[k].lon, s0.lat, s0.lon)
                if d < bestD { bestD = d; bestI = k }
                k += 1
            }
            var endIndex: Int?
            var j = bestI + 1
            while j < pts.count, pts[j].d - pts[bestI].d <= length * 1.35 + 60 {
                if pts[j].d - pts[bestI].d >= length * 0.75, near(pts[j], sN, radius) {
                    var bestJ = j
                    var bestDJ = Geo.fastDistance(pts[j].lat, pts[j].lon, sN.lat, sN.lon)
                    var m = j + 1
                    while m < pts.count, near(pts[m], sN, radius) {
                        let d = Geo.fastDistance(pts[m].lat, pts[m].lon, sN.lat, sN.lon)
                        if d < bestDJ { bestDJ = d; bestJ = m }
                        m += 1
                    }
                    endIndex = bestJ
                    break
                }
                j += 1
            }
            if let e = endIndex {
                let slice = pts[bestI...e]
                let followsPath = checkpoints.allSatisfy { cp in slice.contains { near($0, cp, 45) } }
                if followsPath {
                    results.append((pts[bestI].t, pts[e].t))
                    i = e + 1
                    continue
                }
            }
            i = k
        }
        return results
    }
}
