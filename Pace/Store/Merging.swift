import Foundation

/// A user-created merge of several workouts into one (e.g. after accidentally ending a run instead of pausing).
/// Apple Health data is never modified; the merge is applied on top and can be undone.
struct ActivityMerge: Codable, Hashable, Identifiable {
    var id: UUID
    var parts: [UUID]
    var createdAt: Date
}

enum MergeEngine {
    static func apply(_ raw: [ActivitySummary], merges: [ActivityMerge]) -> [ActivitySummary] {
        guard !merges.isEmpty else { return raw }
        let byID = Dictionary(raw.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var hidden = Set<UUID>()
        var merged: [ActivitySummary] = []
        for m in merges {
            let parts = m.parts.compactMap { byID[$0] }
            guard parts.count >= 2 else { continue }
            hidden.formUnion(parts.map(\.id))
            merged.append(summary(id: m.id, parts: parts))
        }
        return (raw.filter { !hidden.contains($0.id) } + merged).sorted { $0.start > $1.start }
    }

    static func summary(id: UUID, parts unsorted: [ActivitySummary]) -> ActivitySummary {
        let p = unsorted.sorted { $0.start < $1.start }
        let time = p.reduce(0) { $0 + $1.movingTime }
        func weighted(_ value: (ActivitySummary) -> Double?) -> Double? {
            let pairs = p.compactMap { s in value(s).map { ($0, s.movingTime) } }
            let w = pairs.reduce(0) { $0 + $1.1 }
            return w > 0 ? pairs.reduce(0) { $0 + $1.0 * $1.1 } / w : nil
        }
        func total(_ value: (ActivitySummary) -> Double?) -> Double? {
            let v = p.compactMap(value)
            return v.isEmpty ? nil : v.reduce(0, +)
        }
        return ActivitySummary(
            id: id, sport: p[0].sport, isIndoor: p.allSatisfy(\.isIndoor),
            start: p[0].start, end: p.map(\.end).max() ?? p[0].end, movingTime: time,
            distance: p.reduce(0) { $0 + $1.distance },
            energy: total(\.energy), elevationGain: total(\.elevationGain),
            avgHR: weighted(\.avgHR), maxHR: p.compactMap(\.maxHR).max(),
            avgPower: weighted(\.avgPower), avgCadence: weighted(\.avgCadence),
            temperature: p.first?.temperature, humidity: p.first?.humidity,
            sourceName: p[0].sourceName
        )
    }

    /// Joins part details onto one timeline. Gaps between parts become pauses; each part becomes a lap.
    static func combine(_ parts: [(ActivitySummary, ActivityDetail)], start: Date) -> ActivityDetail {
        var out = ActivityDetail()
        var distanceOffset = 0.0
        var previousEnd: Double?
        for (s, d) in parts.sorted(by: { $0.0.start < $1.0.start }) {
            let off = s.start.timeIntervalSince(start)
            func shift(_ a: [TimedValue]) -> [TimedValue] { a.map { TimedValue(t: $0.t + off, v: $0.v) } }
            if let pe = previousEnd, off > pe { out.pauses.append(Lap(start: pe, end: off)) }
            out.heartRate += shift(d.heartRate)
            out.cadence += shift(d.cadence)
            out.power += shift(d.power)
            out.strideLength += shift(d.strideLength)
            out.verticalOscillation += shift(d.verticalOscillation)
            out.groundContactTime += shift(d.groundContactTime)
            out.distance += d.distance.map { TimedValue(t: $0.t + off, v: $0.v + distanceOffset) }
            out.route += d.route.map { var p = $0; p.t += off; return p }
            out.pauses += d.pauses.map { Lap(start: $0.start + off, end: $0.end + off) }
            if d.laps.count > 1 {
                out.laps += d.laps.map { Lap(start: $0.start + off, end: $0.end + off) }
            } else {
                out.laps.append(Lap(start: off, end: off + s.elapsedTime))
            }
            previousEnd = off + s.elapsedTime
            distanceOffset += d.distance.last?.v ?? s.distance
        }
        return out.finalized()
    }
}

extension AppModel {
    func mergeRecord(for id: UUID) -> ActivityMerge? { user.merges.first { $0.id == id } }

    /// The original workouts behind a merged activity, oldest first.
    func mergeParts(for id: UUID) -> [ActivitySummary]? {
        guard let m = mergeRecord(for: id) else { return nil }
        let parts = rawActivities.filter { m.parts.contains($0.id) }.sorted { $0.start < $1.start }
        return parts.count >= 2 ? parts : nil
    }

    /// Same-sport workouts close in time that could be merged with this one.
    func mergeCandidates(for a: ActivitySummary) -> [ActivitySummary] {
        activities.filter { $0.id != a.id && $0.sport == a.sport && abs($0.start.timeIntervalSince(a.start)) < 12 * 3600 }
            .sorted { $0.start < $1.start }
    }

    /// Merges the given activities (already-merged ones are expanded). Returns the merged activity's id.
    @discardableResult
    func merge(_ list: [ActivitySummary]) -> UUID? {
        var partIDs: [UUID] = []
        var absorbed: [UUID] = []
        for a in list {
            if let m = mergeRecord(for: a.id) { partIDs += m.parts; absorbed.append(m.id) } else { partIDs.append(a.id) }
        }
        partIDs = Array(Set(partIDs))
        guard partIDs.count >= 2 else { return nil }
        let id = UUID()
        let earliest = list.min { $0.start < $1.start }
        var u = user
        if let e = earliest, let note = u.annotations[e.id] { u.annotations[id] = note }
        u.merges.removeAll { absorbed.contains($0.id) }
        u.merges.append(ActivityMerge(id: id, parts: partIDs, createdAt: Date()))
        user = u
        rebuildActivities()
        startAnalysis()
        return id
    }

    func unmerge(_ a: ActivitySummary) {
        user.merges.removeAll { $0.id == a.id }
        rebuildActivities()
        startAnalysis()
    }
}
