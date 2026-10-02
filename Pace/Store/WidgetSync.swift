import Foundation
import WidgetKit

extension AppModel {
    /// Writes the widget/Siri snapshot to the App Group and reloads widgets when it changed.
    func syncWidgets() {
        let fmt = Fmt(units: user.units)
        let cal = Calendar.current
        guard let week = cal.dateInterval(of: .weekOfYear, for: Date()),
              let year = cal.dateInterval(of: .year, for: Date()) else { return }
        let t = totals(sport: nil, from: week.start, to: week.end)

        let daily: [Double] = (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: week.start)!
            let e = cal.date(byAdding: .day, value: 1, to: d)!
            return totals(sport: nil, from: d, to: e).time / 60
        }
        let symbols = cal.veryShortWeekdaySymbols
        let letters = Array(symbols[(cal.firstWeekday - 1)...] + symbols[..<(cal.firstWeekday - 1)])
        let todayIndex = min(6, max(0, cal.dateComponents([.day], from: week.start, to: Date()).day ?? 0))

        var goal: WidgetSnapshot.Goal?
        if let g = user.goals.first(where: { $0.period == .week }) ?? user.goals.first {
            let value = progress(for: g)
            goal = .init(label: "\(g.period.name) \(g.sport?.name ?? "") \(g.metric.name)".replacingOccurrences(of: "  ", with: " "),
                         progress: value / max(g.target, 1),
                         valueText: fmt.goalValue(value, metric: g.metric),
                         targetText: fmt.goalValue(g.target, metric: g.metric))
        }

        let point = insights.fitness.last
        let status = TrainingStatus(point: point)
        let weekEffort = activities.filter { $0.start >= week.start }.reduce(0) { $0 + (insights.effort[$1.id] ?? 0) }

        // Consecutive weeks with at least one workout.
        let weeks = Set(activities.compactMap { cal.dateInterval(of: .weekOfYear, for: $0.start)?.start })
        var w = week.start
        if !weeks.contains(w) { w = cal.date(byAdding: .weekOfYear, value: -1, to: w)! }
        var streak = 0
        while weeks.contains(w) { streak += 1; w = cal.date(byAdding: .weekOfYear, value: -1, to: w)! }

        let yearTotals = totals(sport: nil, from: year.start, to: year.end)

        var last: WidgetSnapshot.LastActivity?
        if let a = activities.first {
            let ps = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
            last = .init(id: a.id, title: title(for: a), sportName: a.sport.name, sportSymbol: a.sport.symbol, date: a.start,
                         primaryText: a.hasDistance ? fmt.distanceWithUnit(a.distance) : fmt.durationShort(a.movingTime),
                         secondaryText: a.hasDistance ? "\(ps.0) \(ps.1)" : (a.avgHR.map { "\(Int($0)) bpm" } ?? ""),
                         timeText: fmt.duration(a.movingTime), effort: insights.effort[a.id],
                         route: a.isIndoor ? [] : Self.normalizedRoute(analyses[a.id]?.track ?? []))
        }

        let snapshot = WidgetSnapshot(
            generated: Date(), distanceUnit: fmt.distLabel,
            weekDistanceValue: fmt.distance(t.distance, decimals: 1), weekTimeText: fmt.durationShort(t.time),
            weekElevationText: fmt.elevationWithUnit(t.elevation), weekCount: t.count, weekEffort: weekEffort,
            dailyMinutes: daily, dayLetters: letters, todayIndex: todayIndex, goal: goal,
            statusTitle: status.title, statusSymbol: status.symbol, statusMessage: status.message,
            fitness: point.map { $0.fitness.rounded() }, fatigue: point.map { $0.fatigue.rounded() }, form: point.map { $0.form.rounded() },
            streakWeeks: streak, yearDistanceText: fmt.distanceWithUnit(yearTotals.distance, decimals: 0), last: last
        )
        if snapshot.save() { WidgetCenter.shared.reloadAllTimelines() }
    }

    static func normalizedRoute(_ track: [TrackPoint]) -> [[Double]] {
        guard track.count > 1 else { return [] }
        var pts = Geo.simplify(track, epsilon: 10, lat: \.lat, lon: \.lon)
        if pts.count > 90 { pts = stride(from: 0, to: pts.count, by: Int(ceil(Double(pts.count) / 90))).map { pts[$0] } + [pts.last!] }
        let lats = pts.map(\.lat), lons = pts.map(\.lon)
        let minLat = lats.min()!, maxLat = lats.max()!, minLon = lons.min()!, maxLon = lons.max()!
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * k, 1e-9), h = max(maxLat - minLat, 1e-9)
        let scale = 1 / max(w, h)
        let ox = (1 - w * scale) / 2, oy = (1 - h * scale) / 2
        return pts.map { [ox + ($0.lon - minLon) * k * scale, oy + (maxLat - $0.lat) * scale] }
    }
}
