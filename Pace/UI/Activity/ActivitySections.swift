import SwiftUI
import Charts

struct EffortZonesCard: View {
    let activity: ActivitySummary
    let zoneSeconds: [Double]
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let total = max(1, zoneSeconds.reduce(0, +))
        let effort = model.insights.effort[activity.id] ?? 0
        let typical = typicalEffort
        VStack(alignment: .leading, spacing: 14) {
            CardHeader("Relative Effort", subtitle: "Heart-rate based training load (TRIMP)")
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(effort.rounded()))")
                        .scaledFont(44, weight: .bold, design: .rounded)
                        .foregroundStyle(EffortLevel.color(effort))
                        .monospacedDigit()
                    Text(EffortLevel.label(effort)).font(.subheadline.weight(.semibold))
                }
                Spacer()
                if let typical, typical > 0 {
                    let ratio = effort / typical
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ratio >= 1 ? "\(Int(((ratio - 1) * 100).rounded()))% harder" : "\(Int(((1 - ratio) * 100).rounded()))% easier")
                            .font(.subheadline.weight(.semibold))
                        Text("than your typical \(activity.sport.name.lowercased())")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            VStack(spacing: 8) {
                ForEach((0..<5).reversed(), id: \.self) { z in
                    let r = model.zones.range(of: z)
                    HStack(spacing: 10) {
                        Text("Z\(z + 1)")
                            .font(.caption.weight(.bold))
                            .frame(width: 24, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(HRZones.names[z]).font(.caption)
                                Text(r.1.map { "\(r.0)–\($0)" } ?? "\(r.0)+").font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Text(fmt.durationShort(zoneSeconds[z]))
                                    .font(.caption.monospacedDigit())
                                Text("\(Int((zoneSeconds[z] / total * 100).rounded()))%")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .frame(width: 36, alignment: .trailing)
                            }
                            GeometryReader { g in
                                Capsule().fill(HRZones.colors[z])
                                    .frame(width: max(4, g.size.width * zoneSeconds[z] / total))
                            }
                            .frame(height: 6)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }

    private var typicalEffort: Double? {
        let peers = model.activities.filter { $0.sport == activity.sport && $0.id != activity.id }
            .compactMap { model.insights.effort[$0.id] }
        guard peers.count >= 3 else { return nil }
        return SeriesMath.percentile(peers, 0.5)
    }
}

struct SplitsTable: View {
    let splits: [Split]
    let sport: Sport
    let label: String
    @Environment(\.fmt) private var fmt

    var body: some View {
        let speeds = splits.map(\.speed)
        let maxS = speeds.max() ?? 1, minS = (speeds.min() ?? 0) * 0.85
        let fastest = splits.filter { $0.distance > fmt.distUnit * 0.5 }.max { $0.speed < $1.speed }?.index
        let showHR = splits.contains { $0.avgHR != nil }
        let showElev = splits.contains { $0.elevationChange != nil }
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
            GridRow {
                Text(label)
                Text(fmt.paceOrSpeedLabel(sport))
                Text("").gridColumnAlignment(.leading)
                if showElev { Text("Elev").gridColumnAlignment(.trailing) }
                if showHR { Text("HR").gridColumnAlignment(.trailing) }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            ForEach(splits) { s in
                GridRow {
                    Text(s.distance < fmt.distUnit * 0.95 && label != "Lap" ? fmt.distance(s.distance) : "\(s.index)")
                        .font(.subheadline.monospacedDigit())
                    Text(fmt.paceOrSpeed(s.speed, sport: sport).0)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    GeometryReader { g in
                        let f = maxS > minS ? (s.speed - minS) / (maxS - minS) : 1
                        Capsule()
                            .fill(s.index == fastest ? Color.brand : Color.brand.opacity(0.45))
                            .frame(width: max(6, g.size.width * f), height: 10)
                            .frame(maxHeight: .infinity)
                    }
                    .frame(height: 18)
                    if showElev {
                        Text(s.elevationChange.map { (v: Double) in "\(v >= 0 ? "+" : "")\(fmt.elevation(v))" } ?? "–")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if showHR {
                        Text(s.avgHR.map { "\(Int($0.rounded()))" } ?? "–")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct SplitsCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(\.fmt) private var fmt
    @State private var showGAP = false

    var body: some View {
        let splits = Analyzer.splits(detail, unit: fmt.distUnit)
        if splits.count > 1 {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Splits", subtitle: "Per \(fmt.isMetric ? "kilometer" : "mile")") {
                    if activity.sport == .run, splits.contains(where: { $0.gapSpeed != nil }) {
                        Toggle("GAP", isOn: $showGAP)
                            .toggleStyle(.button)
                            .font(.caption.weight(.semibold))
                            .accessibilityHint("Show grade-adjusted pace")
                    }
                }
                SplitsTable(
                    splits: showGAP ? splits.map { s in
                        Split(index: s.index, distance: s.distance,
                              duration: s.gapSpeed.map { s.distance / max($0, 0.1) } ?? s.duration,
                              elevationChange: s.elevationChange, avgHR: s.avgHR, avgCadence: s.avgCadence, gapSpeed: s.gapSpeed)
                    } : splits,
                    sport: activity.sport,
                    label: fmt.distLabel.uppercased()
                )
                if showGAP {
                    Text("Grade-adjusted pace estimates your equivalent effort on flat ground.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .card()
        }
    }
}

struct LapsCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail

    var body: some View {
        let laps = Analyzer.laps(detail)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader("Laps", subtitle: "\(laps.count) laps recorded on your watch")
            LapsList(laps: laps, sport: activity.sport)
        }
        .card()
    }
}

struct LapsList: View {
    let laps: [Split]
    let sport: Sport
    @Environment(\.fmt) private var fmt

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                Text("Lap"); Text("Dist"); Text("Time"); Text(fmt.paceOrSpeedLabel(sport)); Text("HR")
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(laps) { l in
                GridRow {
                    Text("\(l.index)")
                    Text(fmt.shortDistance(l.distance))
                    Text(fmt.duration(l.duration))
                    Text(fmt.paceOrSpeed(l.speed, sport: sport).0).fontWeight(.semibold)
                    Text(l.avgHR.map { "\(Int($0))" } ?? "–").foregroundStyle(.secondary)
                }
                .font(.subheadline.monospacedDigit())
            }
        }
    }
}

struct BestEffortsCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let efforts = model.analyses[activity.id]?.bestEfforts ?? [:]
        let defs = Efforts.definitions(for: activity.sport).filter { efforts[$0.id] != nil }
        if !defs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Best Efforts", subtitle: "Fastest segments within this activity")
                ForEach(defs) { def in
                    let secs = efforts[def.id]!
                    HStack {
                        Text(def.name).font(.subheadline)
                        if let r = model.insights.rank(effort: def.id, activity: activity.id) {
                            RankBadge(rank: r)
                        }
                        Spacer()
                        Text(fmt.paceOrSpeed(def.meters / secs, sport: activity.sport).0 + fmt.paceOrSpeed(def.meters / secs, sport: activity.sport).1)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(fmt.duration(secs))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(minWidth: 64, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    if def != defs.last { Divider() }
                }
            }
            .card()
        }
    }
}

struct PowerCurveCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model

    var body: some View {
        let curve = model.analyses[activity.id]?.powerCurve ?? [:]
        if curve.count > 2 {
            let pts = curve.sorted { $0.key < $1.key }
            let best = model.insights.powerBests
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Power Curve", subtitle: "Best average power for each duration")
                Chart {
                    ForEach(pts, id: \.key) { p in
                        LineMark(x: .value("Duration", Double(p.key)), y: .value("Watts", p.value), series: .value("S", "This"))
                            .foregroundStyle(Color.brand)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Duration", Double(p.key)), y: .value("Watts", p.value))
                            .foregroundStyle(Color.brand)
                            .symbolSize(20)
                    }
                    ForEach(Efforts.powerDurations.filter { best[$0] != nil }, id: \.self) { d in
                        LineMark(x: .value("Duration", Double(d)), y: .value("Watts", best[d]!.value), series: .value("S", "Best"))
                            .foregroundStyle(Color.secondary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .interpolationMethod(.monotone)
                    }
                }
                .chartXScale(domain: 5...3600, type: .log)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: [5, 30, 60, 300, 1200, 3600]) { v in
                        AxisGridLine()
                        AxisValueLabel { Text(Efforts.durationLabel(Int(v.as(Double.self) ?? 0))) }
                    }
                }
                .frame(height: 180)
                StatRow(spacing: 6) {
                    ForEach([5, 60, 300, 1200], id: \.self) { d in
                        StatTile(label: Efforts.durationLabel(d), value: curve[d].map { "\(Int($0))" } ?? "–", unit: "W")
                    }
                }
                Label("Dashed line: your all-time best", systemImage: "line.diagonal")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .card()
        }
    }
}

struct SegmentEffortsCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let list = model.segmentEfforts(in: activity.id)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Segments", subtitle: list.count == 1 ? "1 segment effort" : "\(list.count) segment efforts")
                ForEach(list, id: \.1.id) { seg, effort, rank in
                    NavigationLink(value: seg) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(seg.name).font(.subheadline.weight(.semibold))
                                    if rank <= 3 { RankBadge(rank: rank) }
                                }
                                Text("\(fmt.distanceWithUnit(seg.distance)) · #\(rank) of \(model.efforts(for: seg).count)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(fmt.duration(effort.elapsed)).font(.subheadline.monospacedDigit())
                            Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
            }
            .card()
        }
    }
}

struct MatchedActivitiesCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let ids = model.insights.routeGroups[activity.id] ?? []
        let matched = ids.compactMap { model.activity($0) }.sorted { $0.start < $1.start }
        if matched.count > 1 {
            let avg = matched.reduce(0) { $0 + $1.movingTime } / Double(matched.count)
            let rank = (matched.sorted { $0.movingTime < $1.movingTime }.firstIndex { $0.id == activity.id } ?? 0) + 1
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Matched \(activity.sport.plural)", subtitle: "You've done this route \(matched.count) times")
                StatRow {
                    StatTile(label: "This effort", value: "#\(rank)", unit: "of \(matched.count)")
                    StatTile(label: "vs. average", value: delta(activity.movingTime - avg))
                    StatTile(label: "Fastest", value: fmt.duration(matched.map(\.movingTime).min() ?? 0))
                }
                Chart(matched) { m in
                    LineMark(x: .value("Date", m.start), y: .value("Time", m.movingTime / 60))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                    PointMark(x: .value("Date", m.start), y: .value("Time", m.movingTime / 60))
                        .foregroundStyle(m.id == activity.id ? Color.brand : Color.secondary)
                        .symbolSize(m.id == activity.id ? 90 : 30)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel("Minutes")
                .frame(height: 150)
            }
            .card()
        }
    }

    private func delta(_ s: Double) -> String {
        (s <= 0 ? "-" : "+") + fmt.mmss(abs(s))
    }
}

struct ActivityInfoCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let a = activity
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Details")
            row("Source", a.sourceName, "applewatch")
            if a.isIndoor { row("Location", "Indoor", "house") }
            if let h = a.humidity { row("Humidity", "\(Int(h))%", "humidity") }
            row("Started", a.start.formatted(date: .abbreviated, time: .shortened), "clock")
            row("Finished", a.end.formatted(date: .omitted, time: .shortened), "flag.checkered")
            if a.sport.tracksDistance {
                gearMenu
            }
        }
        .card()
    }

    private func row(_ label: String, _ value: String, _ symbol: String) -> some View {
        HStack {
            Label(label, systemImage: symbol).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline)
        }
    }

    private var gearMenu: some View {
        let options = model.user.gear.filter { !$0.isRetired }
        let current = model.gear(for: activity)
        return HStack {
            Label("Gear", systemImage: "shoeprints.fill").font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Menu {
                Button("None") { setGear(nil) }
                ForEach(options) { g in
                    Button(g.name) { setGear(g.id) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(current?.name ?? (options.isEmpty ? "Add gear in You tab" : "Choose"))
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.subheadline)
            }
            .disabled(options.isEmpty)
        }
    }

    private func setGear(_ id: UUID?) {
        var a = model.annotation(for: activity.id)
        a.gearID = id
        model.setAnnotation(a, for: activity.id)
    }
}
