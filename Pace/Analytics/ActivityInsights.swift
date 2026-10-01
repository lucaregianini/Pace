import SwiftUI

struct InsightItem: Identifiable {
    let id = UUID()
    let symbol: String
    let color: Color
    let text: String
}

/// Rule-based coaching notes generated on-device for a single activity.
@MainActor
enum ActivityInsights {
    static func build(activity a: ActivitySummary, detail d: ActivityDetail, model: AppModel, fmt: Fmt) -> [InsightItem] {
        var out: [InsightItem] = []
        let unitName = fmt.distLabel

        // Records
        if let efforts = model.analyses[a.id]?.bestEfforts {
            let ranked = Efforts.definitions(for: a.sport).compactMap { def -> (EffortDefinition, Int, Double)? in
                guard let secs = efforts[def.id], let r = model.insights.rank(effort: def.id, activity: a.id) else { return nil }
                return (def, r, secs)
            }
            if let top = ranked.filter({ $0.1 == 1 }).last {
                out.append(.init(symbol: "trophy.fill", color: .yellow, text: "New personal record: \(top.0.name) in \(fmt.duration(top.2))."))
            } else if let second = ranked.min(by: { $0.1 < $1.1 }) {
                out.append(.init(symbol: "medal.fill", color: .orange,
                                 text: "Your \(second.1 == 2 ? "2nd" : "3rd")-fastest \(second.0.name) ever (\(fmt.duration(second.2)))."))
            }
        }

        // Pacing
        let splits = Analyzer.splits(d, unit: fmt.distUnit).filter { $0.distance > fmt.distUnit * 0.95 }
        if splits.count >= 3, a.sport.usesPace {
            let half = splits.count / 2
            let first = splits.prefix(half), second = splits.suffix(half)
            let p1 = first.reduce(0) { $0 + $1.duration } / Double(first.count)
            let p2 = second.reduce(0) { $0 + $1.duration } / Double(second.count)
            let diff = p2 - p1
            if diff < -2 {
                out.append(.init(symbol: "arrow.down.right.circle.fill", color: .green,
                                 text: "Negative split — your second half was \(Int(-diff.rounded()))s/\(unitName) faster than the first."))
            } else if diff > 8 {
                out.append(.init(symbol: "arrow.up.right.circle.fill", color: .orange,
                                 text: "You slowed by \(Int(diff.rounded()))s/\(unitName) in the second half. Try starting a little easier."))
            }
            let paces = splits.map(\.duration)
            let mean = paces.reduce(0, +) / Double(paces.count)
            let sd = sqrt(paces.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(paces.count))
            if sd / mean < 0.025 {
                out.append(.init(symbol: "metronome.fill", color: .blue,
                                 text: "Very even pacing: splits stayed within ±\(Int(sd.rounded()))s/\(unitName)."))
            }
        }

        // Aerobic decoupling (pace:HR drift)
        if a.movingTime > 1500, d.heartRate.count > 20, d.speed.count > 20, a.hasDistance {
            let mid = a.movingTime / 2
            func ratio(_ from: Double, _ to: Double) -> Double? {
                guard let s = SeriesMath.average(d.speed, from: from, to: to),
                      let h = SeriesMath.average(d.heartRate, from: from, to: to), h > 0 else { return nil }
                return s / h
            }
            if let r1 = ratio(300, mid), let r2 = ratio(mid, a.movingTime), r1 > 0 {
                let drift = (r1 - r2) / r1 * 100
                if drift < 1 && drift > -10 {
                    out.append(.init(symbol: "heart.circle.fill", color: .red,
                                     text: "No aerobic decoupling — heart rate stayed steady relative to pace all the way through. Strong endurance."))
                } else if drift < 5 {
                    out.append(.init(symbol: "heart.circle.fill", color: .red,
                                     text: String(format: "Aerobic decoupling of %.1f%% — under 5%% means your aerobic endurance handled this well.", drift)))
                } else if drift >= 5 {
                    out.append(.init(symbol: "heart.circle.fill", color: .red,
                                     text: String(format: "Heart rate drifted %.0f%% relative to pace in the second half — a sign of fatigue, heat or dehydration.", drift)))
                }
            }
        }

        // Compared to recent activities
        let recent = model.activities.filter {
            $0.sport == a.sport && $0.id != a.id && $0.start > a.start.addingTimeInterval(-60 * 86400) && $0.start < a.start
        }
        if recent.count >= 4, a.hasDistance {
            if a.distance > (recent.map(\.distance).max() ?? .infinity) {
                out.append(.init(symbol: "arrow.left.and.right.circle.fill", color: .purple,
                                 text: "Your longest \(a.sport.name.lowercased()) in the last two months."))
            }
            let comparable = recent.filter { abs($0.distance - a.distance) / a.distance < 0.35 }
            if comparable.count >= 3 {
                let avg = comparable.reduce(0) { $0 + $1.avgSpeed } / Double(comparable.count)
                if a.avgSpeed > (comparable.map(\.avgSpeed).max() ?? .infinity) {
                    out.append(.init(symbol: "bolt.circle.fill", color: .brand,
                                     text: "Fastest average \(fmt.paceOrSpeedLabel(a.sport).lowercased()) of any similar-length \(a.sport.name.lowercased()) in 60 days."))
                } else if a.sport.usesPace {
                    let delta = fmt.secondsPerUnit(a.avgSpeed) - fmt.secondsPerUnit(avg)
                    if abs(delta) >= 5 {
                        out.append(.init(symbol: "gauge.with.needle.fill", color: .gray,
                                         text: "\(Int(abs(delta).rounded()))s/\(unitName) \(delta < 0 ? "faster" : "slower") than your recent average for this distance."))
                    }
                }
            }
        }

        // Intensity distribution
        if let zones = model.zoneSeconds(for: a.id) {
            let total = zones.reduce(0, +)
            if total > 600, let (z, secs) = zones.enumerated().max(by: { $0.element < $1.element }), secs / total > 0.55 {
                let note: String = switch z {
                case 0, 1: "Mostly easy, Zone \(z + 1) effort — the aerobic base work that builds long-term fitness."
                case 2: "Mostly Zone 3 (tempo). Mixing in truly easy days helps you recover between hard sessions."
                default: "A hard session: most of it in Zone \(z + 1). Plan an easy day next."
                }
                out.append(.init(symbol: "chart.bar.fill", color: HRZones.colors[z], text: note))
            }
        }

        if let e = model.elevation(for: a), a.distance > 1000, e / (a.distance / 1000) > 20, !a.isIndoor {
            out.append(.init(symbol: "mountain.2.fill", color: .green,
                             text: "Hilly: \(fmt.elevationWithUnit(e)) of climbing (\(Int((e / (a.distance / 1000)).rounded())) m per km)."))
        }
        if let t = a.temperature, t >= 25 {
            out.append(.init(symbol: "sun.max.fill", color: .orange, text: "Hot conditions (\(fmt.temperature(t))) raise heart rate — the effort counts for more than the pace shows."))
        }
        return out
    }
}

/// Pace zones derived from threshold pace (VDOT).
enum PaceZones {
    static let names = ["Recovery", "Endurance", "Tempo", "Threshold", "VO₂max", "Anaerobic"]
    static let fractions = [0.78, 0.88, 0.95, 1.03, 1.12]
    static let colors: [Color] = [.gray, .green, .yellow, .orange, .red, .purple]

    static func thresholdSpeed(vdot: Double) -> Double { RunningCalc.velocity(atVO2: vdot * 0.88) }

    static func seconds(speed: [TimedValue], threshold: Double) -> [Double] {
        var out = [Double](repeating: 0, count: 6)
        for i in speed.indices where speed[i].v > 0.8 {
            let dt = i + 1 < speed.count ? min(10, speed[i + 1].t - speed[i].t) : 2
            let f = speed[i].v / threshold
            out[fractions.firstIndex { f < $0 } ?? 5] += max(0, dt)
        }
        return out
    }
}
