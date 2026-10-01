import Foundation

struct RecordEntry: Identifiable, Hashable {
    let activityID: UUID
    let value: Double
    let date: Date
    var id: UUID { activityID }
}

/// Cross-activity results derived from the per-activity analyses.
struct Insights {
    var effort: [UUID: Double] = [:]
    var fitness: [FitnessPoint] = []
    /// Effort id → all entries, fastest first.
    var bestEfforts: [String: [RecordEntry]] = [:]
    /// Duration → best power entry (all time and last 90 days).
    var powerBests: [Int: RecordEntry] = [:]
    var powerBests90: [Int: RecordEntry] = [:]
    var routeGroups: [UUID: [UUID]] = [:]
    var observedMaxHR: Double?

    func rank(effort id: String, activity: UUID) -> Int? {
        guard let list = bestEfforts[id], let idx = list.prefix(3).firstIndex(where: { $0.activityID == activity }) else { return nil }
        return idx + 1
    }

    static func compute(activities: [ActivitySummary], analyses: [UUID: ActivityAnalysis], zones: HRZones) -> Insights {
        var ins = Insights()
        let cal = Calendar.current
        var loads: [Date: Double] = [:]
        let cutoff90 = Date().addingTimeInterval(-90 * 86400)
        let cutoffYear = Date().addingTimeInterval(-365 * 86400)
        var maxHRs: [Double] = []

        for a in activities {
            if a.start > cutoffYear, let m = a.maxHR { maxHRs.append(m) }
            guard let an = analyses[a.id] else { continue }

            if !an.hrHistogram.isEmpty {
                let e = zones.trimp(histogram: an.hrHistogram)
                ins.effort[a.id] = e
                loads[cal.startOfDay(for: a.start), default: 0] += e
            }

            for (key, secs) in an.bestEfforts {
                ins.bestEfforts[key, default: []].append(RecordEntry(activityID: a.id, value: secs, date: a.start))
            }

            for (dur, watts) in an.powerCurve {
                let entry = RecordEntry(activityID: a.id, value: watts, date: a.start)
                if watts > (ins.powerBests[dur]?.value ?? 0) { ins.powerBests[dur] = entry }
                if a.start > cutoff90, watts > (ins.powerBests90[dur]?.value ?? 0) { ins.powerBests90[dur] = entry }
            }
        }
        for key in ins.bestEfforts.keys { ins.bestEfforts[key]?.sort { $0.value < $1.value } }
        ins.fitness = FitnessModel.compute(dailyLoads: loads)

        // Ignore spurious optical spikes: use a high percentile of per-activity maxima.
        if maxHRs.count >= 3, let p = SeriesMath.percentile(maxHRs, 0.97) { ins.observedMaxHR = p }

        let candidates = activities.compactMap { a -> RouteMatcher.Candidate? in
            guard let t = analyses[a.id]?.track, t.count > 3 else { return nil }
            return .init(id: a.id, sport: a.sport, distance: a.distance, track: t)
        }
        ins.routeGroups = RouteMatcher.groups(candidates)
        return ins
    }
}
