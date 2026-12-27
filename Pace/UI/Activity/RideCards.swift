import SwiftUI

extension AppModel {
    /// Functional threshold power: user value, else 95% of best 20-min power (90 days, then all-time).
    var ftp: Double? {
        if let f = user.ftp { return f }
        if let p = insights.powerBests90[1200]?.value ?? insights.powerBests[1200]?.value { return (p * 0.95).rounded() }
        return nil
    }
}

enum PowerZones {
    static let fractions = [0.55, 0.75, 0.90, 1.05, 1.20, 1.50]
    static let names = ["Active Recovery", "Endurance", "Tempo", "Threshold", "VO₂max", "Anaerobic", "Neuromuscular"]
    static let colors: [Color] = [.gray, .blue, .green, .yellow, .orange, .red, .purple]

    static func seconds(_ power: [TimedValue], ftp: Double) -> [Double] {
        var out = [Double](repeating: 0, count: 7)
        for i in power.indices {
            let dt = i + 1 < power.count ? min(10, power[i + 1].t - power[i].t) : 5
            let f = power[i].v / ftp
            out[fractions.firstIndex { f < $0 } ?? 6] += max(0, dt)
        }
        return out
    }
}

struct RidePowerCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        if detail.power.count > 20 {
            let avg = SeriesMath.mean(detail.power) ?? 0
            let rolling = SeriesMath.smoothed(detail.power, window: 30).map(\.v)
            let np = pow(rolling.reduce(0) { $0 + pow($1, 4) } / Double(max(1, rolling.count)), 0.25)
            let maxP = SeriesMath.smoothed(detail.power, window: 5).map(\.v).max() ?? 0
            let weight = model.trends.weight.last?.value
            let ftp = model.ftp
            VStack(alignment: .leading, spacing: 16) {
                CardHeader("Power Analysis", subtitle: ftp.map { "FTP \(Int($0)) W\(model.user.ftp == nil ? " (estimated)" : "")" } ?? "Set your FTP in Settings for intensity and TSS")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
                    StatTile(label: "Normalized", value: "\(Int(np))", unit: "W")
                    StatTile(label: "Average", value: "\(Int(avg))", unit: "W")
                    StatTile(label: "Max (5 s)", value: "\(Int(maxP))", unit: "W")
                    if let ftp {
                        let intensity = np / ftp
                        StatTile(label: "Intensity", value: String(format: "%.2f", intensity))
                        StatTile(label: "TSS", value: "\(Int((activity.movingTime * np * intensity) / (ftp * 3600) * 100))")
                    }
                    StatTile(label: "Variability", value: String(format: "%.2f", avg > 0 ? np / avg : 0))
                    StatTile(label: "Work", value: "\(Int(avg * activity.movingTime / 1000))", unit: "kJ")
                    if let weight { StatTile(label: "W/kg", value: String(format: "%.2f", np / weight)) }
                }
                if let ftp {
                    let secs = PowerZones.seconds(detail.power, ftp: ftp)
                    let total = max(1, secs.reduce(0, +))
                    Text("Time in Power Zones").font(.subheadline.weight(.semibold))
                    ForEach((0..<7).reversed(), id: \.self) { z in
                        HStack(spacing: 12) {
                            Text("Z\(z + 1)").font(.caption.weight(.bold)).frame(width: 24, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(PowerZones.names[z]).font(.caption)
                                    Spacer()
                                    Text(fmt.durationShort(secs[z])).font(.caption.monospacedDigit())
                                    Text("\(Int((secs[z] / total * 100).rounded()))%")
                                        .font(.caption.weight(.semibold).monospacedDigit()).frame(width: 36, alignment: .trailing)
                                }
                                GeometryReader { g in
                                    Capsule().fill(PowerZones.colors[z].gradient).frame(width: max(4, g.size.width * secs[z] / total))
                                }
                                .frame(height: 6)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text("Intensity = normalized power ÷ FTP. TSS 100 ≈ one hour all-out at threshold.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .card()
        }
    }
}

struct RideClimbsCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let climbs = detail.hasRoute ? RunAnalysis.climbs(RunAnalysis.samples(detail)) : []
        if !climbs.isEmpty {
            let weight = model.trends.weight.last?.value
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Climbs", subtitle: "\(climbs.count) climbs · \(fmt.elevationWithUnit(climbs.reduce(0) { $0 + $1.gain })) gained")
                ForEach(climbs) { c in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "mountain.2.fill").foregroundStyle(c.grade > 0.06 ? .red : .orange).accessibilityHidden(true)
                            Text("Climb \(c.id + 1)").font(.subheadline.weight(.semibold))
                            Text("\(fmt.distance(c.startX)) → \(fmt.distance(c.endX)) \(fmt.distLabel)").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f%%", c.grade * 100)).font(.subheadline.weight(.bold)).monospacedDigit()
                        }
                        StatRow {
                            StatTile(label: "Gain", value: fmt.elevation(c.gain), unit: fmt.elevLabel)
                            StatTile(label: "Time", value: fmt.duration(c.duration))
                            StatTile(label: "VAM", value: "\(Int(c.vam))", unit: "m/h")
                            if let p = SeriesMath.average(detail.power, from: c.startT, to: c.endT) {
                                StatTile(label: "Power", value: "\(Int(p))", unit: weight.map { String(format: "W · %.1f/kg", p / $0) } ?? "W")
                            } else {
                                StatTile(label: "Speed", value: fmt.speed(c.distance / max(1, c.duration)), unit: fmt.speedLabel)
                            }
                        }
                    }
                    if c.id != climbs.last?.id { Divider() }
                }
            }
            .card()
        }
    }
}
