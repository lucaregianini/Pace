import SwiftUI
import Charts
import MapKit

enum RunMetric: String, CaseIterable, Identifiable {
    case pace, heartRate, elevation, grade, cadence, power, stride, verticalOscillation, groundContact
    var id: String { rawValue }

    var name: String {
        switch self {
        case .pace: "Pace"
        case .heartRate: "Heart Rate"
        case .elevation: "Elevation"
        case .grade: "Grade"
        case .cadence: "Cadence"
        case .power: "Power"
        case .stride: "Stride Length"
        case .verticalOscillation: "Vertical Oscillation"
        case .groundContact: "Ground Contact Time"
        }
    }

    var color: Color {
        switch self {
        case .pace: .brand
        case .heartRate: .red
        case .elevation: .green
        case .grade: .brown
        case .cadence: .purple
        case .power: .yellow
        case .stride: .teal
        case .verticalOscillation: .indigo
        case .groundContact: .mint
        }
    }

    func raw(_ s: RunSample) -> Double? {
        switch self {
        case .pace: s.speed.flatMap { $0 > 0.5 ? $0 : nil }
        case .heartRate: s.hr
        case .elevation: s.alt
        case .grade: s.grade
        case .cadence: s.cadence
        case .power: s.power
        case .stride: s.stride
        case .verticalOscillation: s.vo
        case .groundContact: s.gct
        }
    }

    /// Value as plotted. Pace is negative seconds so faster sits higher.
    func plot(_ v: Double, _ fmt: Fmt) -> Double {
        switch self {
        case .pace: -fmt.secondsPerUnit(v)
        case .elevation: fmt.elevationValue(v)
        case .grade: v * 100
        case .stride: fmt.isMetric ? v : v * 3.28084
        default: v
        }
    }

    func label(_ p: Double, _ fmt: Fmt) -> String {
        switch self {
        case .pace: fmt.mmss(-p)
        case .grade: String(format: "%.0f%%", p)
        case .stride: String(format: "%.2f", p)
        case .verticalOscillation: String(format: "%.1f", p)
        default: "\(Int(p.rounded()))"
        }
    }

    func unit(_ fmt: Fmt) -> String {
        switch self {
        case .pace: "/\(fmt.distLabel)"
        case .heartRate: "bpm"
        case .elevation: fmt.elevLabel
        case .grade: ""
        case .cadence: "spm"
        case .power: "W"
        case .stride: fmt.isMetric ? "m" : "ft"
        case .verticalOscillation: "cm"
        case .groundContact: "ms"
        }
    }
}

struct RunAnalysisView: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var data: RunAnalysisData?
    @State private var points: [RunMetric: [ChartPoint]] = [:]
    @State private var coords: [CLLocationCoordinate2D] = []
    @State private var tab = 0
    @State private var selection: Double?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $tab) {
                Text("Charts").tag(0)
                Text("Splits").tag(1)
                Text("Form").tag(2)
                Text("Efficiency").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if let data {
                switch tab {
                case 0: chartsTab(data)
                case 1: scroll { RunSplitsSection(activity: activity, detail: detail, data: data) }
                case 2: scroll { RunFormSection(activity: activity, data: data) }
                default: scroll { RunEfficiencySection(activity: activity, detail: detail, data: data) }
                }
            } else {
                scroll { SkeletonCard(height: 190); SkeletonCard(height: 110); SkeletonCard(height: 110) }
                    .accessibilityElement()
                    .accessibilityLabel("Analyzing run")
            }
        }
        .background(Color.pageBackground)
        .navigationTitle("Run Analysis")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: activity.id) { await compute() }
    }

    private func scroll<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView {
            VStack(spacing: 16) { content() }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
    }

    private func compute() async {
        let d = detail, s = activity, unit = fmt.distUnit
        let efforts = model.analyses[s.id]?.bestEfforts ?? [:]
        let weight = model.trends.weight.last?.value ?? 70
        let result = await Task.detached(priority: .userInitiated) {
            RunAnalysis.analyze(d, summary: s, bestEfforts: efforts, unit: unit, weightKg: weight)
        }.value
        var pts: [RunMetric: [ChartPoint]] = [:]
        for m in RunMetric.allCases {
            var values = result.samples.compactMap { s in m.raw(s).map { (s.x / unit, m.plot($0, fmt)) } }
            if m == .pace, let med = SeriesMath.percentile(values.map(\.1), 0.5) {
                values = values.map { ($0.0, max($0.1, med * 1.6)) }
            }
            if values.count > 5 { pts[m] = values.map { ChartPoint(x: $0.0, y: $0.1) } }
        }
        coords = Geo.simplify(detail.route, epsilon: 3, lat: \.lat, lon: \.lon).map(\.coordinate)
        points = pts
        data = result
    }

    // MARK: Charts tab

    private func chartsTab(_ data: RunAnalysisData) -> some View {
        let maxX = (data.samples.last?.x ?? 1) / fmt.distUnit
        let sample = selection.flatMap { sel in data.samples.min { abs($0.x / fmt.distUnit - sel) < abs($1.x / fmt.distUnit - sel) } }
        return VStack(spacing: 0) {
            if coords.count > 1, !activity.isIndoor {
                RunScrubMap(coords: coords, marker: sample.flatMap { s in
                    s.lat.flatMap { lat in s.lon.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } }
                })
                .frame(height: 190)
            }
            if activity.isIndoor || coords.count < 2 {
                Label("Treadmill run — distance and pace come from Apple Watch's motion estimate", systemImage: "figure.run.treadmill")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.top, 4)
            }
            ScrubReadout(sample: sample, activity: activity)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(RunMetric.allCases.filter { points[$0] != nil }) { m in
                        if let pts = points[m] {
                            SyncedMetricChart(metric: m, points: pts, maxX: maxX, selection: $selection)
                        }
                    }
                    Text("Drag across any chart — every chart and the map follow your finger.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
            }
        }
    }
}

struct RunScrubMap: View {
    let coords: [CLLocationCoordinate2D]
    let marker: CLLocationCoordinate2D?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position, interactionModes: [.zoom, .pan]) {
            MapPolyline(coordinates: coords)
                .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let s = coords.first {
                Annotation("Start", coordinate: s, anchor: .center) { MapDot(color: .green) }.annotationTitles(.hidden)
            }
            if let marker {
                Annotation("Position", coordinate: marker, anchor: .center) {
                    Circle().fill(Color.white).frame(width: 20, height: 20)
                        .overlay(Circle().fill(Color.blue).padding(4))
                        .shadow(radius: 3)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onAppear { position = .region(Geo.region(for: coords, padding: 1.3)) }
    }
}

struct ScrubReadout: View {
    let sample: RunSample?
    let activity: ActivitySummary
    @Environment(\.fmt) private var fmt

    var body: some View {
        Group {
            if let s = sample {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        item("Distance", fmt.distance(s.x), fmt.distLabel)
                        item("Time", fmt.duration(s.t), nil)
                        if let v = s.speed { item("Pace", fmt.pace(v), "/\(fmt.distLabel)") }
                        if let v = s.hr { item("HR", "\(Int(v))", "bpm") }
                        if let v = s.alt { item("Elev", fmt.elevation(v), fmt.elevLabel) }
                        if let v = s.grade { item("Grade", String(format: "%.1f", v * 100), "%") }
                        if let v = s.cadence { item("Cadence", "\(Int(v))", "spm") }
                        if let v = s.power { item("Power", "\(Int(v))", "W") }
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                Text("Touch a chart to inspect any moment of your run")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(minHeight: 52)
        .background(.bar)
    }

    private func item(_ label: String, _ value: String, _ unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.subheadline.weight(.bold)).monospacedDigit()
                if let unit { Text(unit).font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}

struct SyncedMetricChart: View {
    let metric: RunMetric
    let points: [ChartPoint]
    let maxX: Double
    @Binding var selection: Double?
    @Environment(\.fmt) private var fmt

    var body: some View {
        let ys = points.map(\.y)
        let lo = ys.min() ?? 0, hi = ys.max() ?? 1
        let pad = max((hi - lo) * 0.1, metric == .grade ? 1 : 0.5)
        let domain = (lo - pad)...(hi + pad)
        let avg = ys.reduce(0, +) / Double(max(1, ys.count))
        let selected = selection.flatMap { s in points.min { abs($0.x - s) < abs($1.x - s) } }

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(metric.color).frame(width: 8, height: 8)
                Text(metric.name).font(.subheadline.weight(.semibold))
                Spacer()
                if let selected {
                    Text("\(metric.label(selected.y, fmt)) \(metric.unit(fmt))")
                        .font(.subheadline.weight(.bold)).monospacedDigit()
                } else if metric != .grade && metric != .elevation {
                    Text("avg \(metric.label(avg, fmt)) \(metric.unit(fmt))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Chart {
                if metric == .grade {
                    ForEach(points) { p in
                        BarMark(x: .value("Distance", p.x), yStart: .value("Zero", 0), yEnd: .value("Grade", p.y), width: .fixed(1.6))
                            .foregroundStyle(p.y >= 0 ? Color.orange.opacity(0.8) : Color.blue.opacity(0.8))
                    }
                } else {
                    ForEach(points) { p in
                        AreaMark(x: .value("Distance", p.x), yStart: .value("Base", domain.lowerBound), yEnd: .value(metric.name, p.y))
                            .foregroundStyle(LinearGradient(colors: [metric.color.opacity(0.3), metric.color.opacity(0.02)],
                                                            startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Distance", p.x), y: .value(metric.name, p.y))
                            .foregroundStyle(metric.color)
                            .lineStyle(StrokeStyle(lineWidth: 1.6))
                    }
                }
                if let selected {
                    RuleMark(x: .value("Distance", selected.x))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartXScale(domain: 0...max(maxX, 0.01))
            .chartYScale(domain: domain)
            .chartXSelection(value: $selection)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine()
                    AxisValueLabel { Text(metric.label(v.as(Double.self) ?? 0, fmt)) }
                }
            }
            .frame(height: 110)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(metric.name) over the run")
            .accessibilityValue("Average \(metric.label(avg, fmt)) \(metric.unit(fmt)), range \(metric.label(lo, fmt)) to \(metric.label(hi, fmt))")
        }
        .card(padding: 12)
    }
}

// MARK: Splits section

struct RunSplitsSection: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    let data: RunAnalysisData
    @Environment(\.fmt) private var fmt

    var body: some View {
        let full = data.splits
        if full.count > 1 {
            let paces = full.map { fmt.secondsPerUnit($0.speed) }
            let lo = (paces.min() ?? 0) - 15, hi = (paces.max() ?? 1) + 15
            let fastest = full.filter { $0.distance > fmt.distUnit * 0.9 }.max { $0.speed < $1.speed }?.index
            let avg = fmt.secondsPerUnit(activity.avgSpeed)
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Split Pace", subtitle: "Bars = actual pace · dots = grade-adjusted")
                Chart {
                    ForEach(full) { s in
                        BarMark(x: .value("Split", s.distance < fmt.distUnit * 0.95 ? fmt.distance(s.distance) : "\(s.index)"), yStart: .value("Base", -hi), yEnd: .value("Pace", -fmt.secondsPerUnit(s.speed)))
                            .foregroundStyle(s.index == fastest ? Color.brand : Color.brand.opacity(0.45))
                            .cornerRadius(3)
                        if let g = s.gapSpeed {
                            PointMark(x: .value("Split", s.distance < fmt.distUnit * 0.95 ? fmt.distance(s.distance) : "\(s.index)"), y: .value("GAP", -fmt.secondsPerUnit(g)))
                                .foregroundStyle(Color.primary)
                                .symbolSize(18)
                        }
                    }
                    RuleMark(y: .value("Average", -avg))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .chartYScale(domain: -hi...(-lo))
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine()
                        AxisValueLabel { Text(fmt.mmss(-(v.as(Double.self) ?? 0))) }
                    }
                }
                .frame(height: 180)
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Detailed Splits", subtitle: "Scroll sideways for every metric")
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 12) {
                        GridRow {
                            Text(fmt.distLabel.uppercased()).gridColumnAlignment(.leading)
                            Text("Time"); Text("Pace"); Text("GAP"); Text("Avg HR"); Text("Max HR")
                            Text("↑ \(fmt.elevLabel)"); Text("↓ \(fmt.elevLabel)"); Text("Cadence"); Text("Stride"); Text("Power")
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Divider()
                        ForEach(full) { s in
                            GridRow {
                                Text(s.distance < fmt.distUnit * 0.95 ? fmt.distance(s.distance) : "\(s.index)")
                                    .fontWeight(.semibold).gridColumnAlignment(.leading)
                                Text(fmt.duration(s.duration))
                                Text(fmt.pace(s.speed)).fontWeight(.semibold).foregroundStyle(s.index == fastest ? Color.brand : .primary)
                                Text(s.gapSpeed.map { fmt.pace($0) } ?? "–")
                                Text(s.avgHR.map { "\(Int($0))" } ?? "–")
                                Text(s.maxHR.map { "\(Int($0))" } ?? "–")
                                Text(fmt.elevation(s.elevUp))
                                Text(fmt.elevation(s.elevDown))
                                Text(s.cadence.map { "\(Int($0))" } ?? "–")
                                Text(s.stride.map { String(format: "%.2f", fmt.isMetric ? $0 : $0 * 3.28084) } ?? "–")
                                Text(s.power.map { "\(Int($0))" } ?? "–")
                            }
                            .font(.subheadline.monospacedDigit())
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .card()
        }

        if !data.intervals.isEmpty {
            IntervalsCard(intervals: data.intervals)
        }

        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Climbs", subtitle: data.climbs.isEmpty
                       ? "No significant climbs detected"
                       : "\(data.climbs.count) climbs · total \(fmt.elevationWithUnit(data.climbs.reduce(0) { $0 + $1.gain })) gained, \(fmt.elevationWithUnit(data.totalDescent)) descended")
            ForEach(data.climbs) { c in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "mountain.2.fill").foregroundStyle(c.grade > 0.06 ? .red : .orange)
                        Text("Climb \(c.id + 1)").font(.subheadline.weight(.semibold))
                        Text("\(fmt.distance(c.startX)) → \(fmt.distance(c.endX)) \(fmt.distLabel)")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f%%", c.grade * 100)).font(.subheadline.weight(.bold)).monospacedDigit()
                    }
                    StatRow {
                        StatTile(label: "Gain", value: fmt.elevation(c.gain), unit: fmt.elevLabel)
                        StatTile(label: "Length", value: fmt.shortDistance(c.distance))
                        StatTile(label: "Time", value: fmt.duration(c.duration))
                        StatTile(label: "VAM", value: "\(Int(c.vam))", unit: "m/h")
                    }
                }
                if c.id != data.climbs.last?.id { Divider() }
            }
        }
        .card()

        if detail.laps.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Watch Laps")
                LapsList(laps: Analyzer.laps(detail), sport: activity.sport)
            }
            .card()
        }
    }
}

struct IntervalsCard: View {
    let intervals: [RunInterval]
    @Environment(\.fmt) private var fmt

    var body: some View {
        let work = intervals.filter(\.isWork)
        let paces = work.map { fmt.secondsPerUnit($0.speed) }
        let mean = paces.reduce(0, +) / Double(max(1, paces.count))
        let spread = (paces.max() ?? 0) - (paces.min() ?? 0)
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Intervals", subtitle: "Auto-detected from your pace")
            StatRow {
                StatTile(label: "Reps", value: "\(work.count)")
                StatTile(label: "Avg Rep Pace", value: fmt.mmss(mean), unit: "/\(fmt.distLabel)")
                StatTile(label: "Spread", value: "\(Int(spread.rounded()))", unit: "s")
            }
            Text(spread < 8 ? "Excellent consistency between reps." : spread < 15 ? "Reps were reasonably consistent." : "Large variation between reps — aim for more even efforts.")
                .font(.caption).foregroundStyle(.secondary)
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("#").gridColumnAlignment(.leading)
                    Text("Type").gridColumnAlignment(.leading)
                    Text("Time"); Text("Dist"); Text("Pace"); Text("HR")
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(intervals) { i in
                    GridRow {
                        Text(i.isWork ? "\(work.firstIndex { $0.id == i.id }.map { $0 + 1 } ?? 0)" : "")
                        Text(i.isWork ? "Work" : "Recovery")
                            .foregroundStyle(i.isWork ? Color.brand : .secondary)
                        Text(fmt.duration(i.duration))
                        Text(fmt.shortDistance(i.distance))
                        Text(fmt.pace(i.speed)).fontWeight(i.isWork ? .semibold : .regular)
                        Text(i.avgHR.map { "\(Int($0))" } ?? "–")
                    }
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(i.isWork ? .primary : .secondary)
                }
            }
        }
        .card()
    }
}

// MARK: Form section

struct RunFormSection: View {
    let activity: ActivitySummary
    let data: RunAnalysisData
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        if data.form.isEmpty {
            EmptyStateView(symbol: "figure.run", title: "No Running Dynamics",
                           message: "Cadence, ground contact time and vertical oscillation are recorded by Apple Watch Series 6 / SE 2 and later during outdoor and treadmill runs.")
        }
        ForEach(data.form) { m in FormGaugeCard(metric: m) }

        if data.avgStride != nil || data.avgPower != nil {
            let weight = model.trends.weight.last?.value ?? 70
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Stride & Power")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
                    if let s = data.avgStride {
                        StatTile(label: "Avg Stride", value: String(format: "%.2f", fmt.isMetric ? s : s * 3.28084), unit: fmt.isMetric ? "m" : "ft")
                    }
                    if let p = data.avgPower {
                        StatTile(label: "Avg Power", value: "\(Int(p))", unit: "W")
                        StatTile(label: "Power/Weight", value: String(format: "%.2f", p / weight), unit: "W/kg")
                    }
                    if let np = data.normalizedPower { StatTile(label: "Normalized", value: "\(Int(np))", unit: "W") }
                    if let mp = data.maxPower { StatTile(label: "Max Power", value: "\(Int(mp))", unit: "W") }
                    if let p = data.avgPower, p > 0 {
                        StatTile(label: "Effectiveness", value: String(format: "%.2f", activity.avgSpeed / (p / weight)))
                    }
                }
                if data.avgPower != nil {
                    Text("Running effectiveness = speed ÷ power per kg. Around 1.0 is typical; higher means more speed for the same power.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .card()
        }

        FormFatigueCard(samples: data.samples)
        SpeedMechanicsCard(samples: data.samples)
    }
}

struct FormGaugeCard: View {
    let metric: FormMetric
    private let colors: [Color] = [.red, .orange, .green, .blue, .purple]

    var body: some View {
        let b = metric.bands
        let lo = b[0] - (b[1] - b[0]), hi = b[3] + (b[3] - b[2])
        let f = max(0, min(1, (metric.value - lo) / (hi - lo)))
        let ordered = metric.higherIsBetter ? colors : colors.reversed()
        let level = metric.level
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(metric.name).font(.headline)
                Spacer()
                Text(String(format: "%.\(metric.decimals)f", metric.value))
                    .font(.title2.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                Text(metric.unit).font(.caption).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        ForEach(0..<5, id: \.self) { i in
                            Rectangle().fill(ordered[i].opacity(0.85))
                        }
                    }
                    .clipShape(Capsule())
                    Circle()
                        .fill(Color.white)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color.primary.opacity(0.7), lineWidth: 2))
                        .offset(x: g.size.width * f - 8)
                }
            }
            .frame(height: 16)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(metric.name) rating")
            .accessibilityValue(FormMetric.levelNames[level])
            HStack {
                Text(FormMetric.levelNames[level])
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors[level])
                Spacer()
            }
            Text(metric.explanation).font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }
}

struct FormFatigueCard: View {
    let samples: [RunSample]
    @Environment(\.fmt) private var fmt

    var body: some View {
        let n = samples.count
        if n > 30 {
            let first = Array(samples.prefix(n / 3)), last = Array(samples.suffix(n / 3))
            let rows: [(String, (RunSample) -> Double?, String, Bool, Int)] = [
                ("Pace", { $0.speed.map { fmt.secondsPerUnit($0) } }, "s/\(fmt.distLabel)", false, 0),
                ("Heart Rate", { $0.hr }, "bpm", false, 0),
                ("Cadence", { $0.cadence }, "spm", true, 0),
                ("Stride", { $0.stride.map { $0 * 100 } }, "cm", true, 0),
                ("Ground Contact", { $0.gct }, "ms", false, 0),
                ("Vertical Osc.", { $0.vo }, "cm", false, 1),
                ("Power", { $0.power }, "W", true, 0),
            ]
            let computed = rows.compactMap { row -> (String, Double, Double, String, Bool, Int)? in
                let a = first.compactMap(row.1), b = last.compactMap(row.1)
                guard a.count > 5, b.count > 5 else { return nil }
                return (row.0, a.reduce(0, +) / Double(a.count), b.reduce(0, +) / Double(b.count), row.2, row.3, row.4)
            }
            if computed.count > 1 {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeader("Form Through the Run", subtitle: "First third vs. last third")
                    Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                        GridRow {
                            Text("").gridColumnAlignment(.leading)
                            Text("Start"); Text("Finish"); Text("Change")
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(computed, id: \.0) { r in
                            let delta = r.2 - r.1
                            GridRow {
                                Text(r.0).font(.subheadline)
                                Text(value(r.1, r.0, r.5))
                                Text(value(r.2, r.0, r.5))
                                Text((delta >= 0 ? "+" : "") + String(format: "%.\(r.5)f", delta) + " " + r.3)
                                    .foregroundStyle(abs(delta) < 0.5 ? .secondary : ((delta > 0) == r.4 ? Color.green : Color.orange))
                            }
                            .font(.subheadline.monospacedDigit())
                        }
                    }
                    Text("Watch for cadence dropping, ground contact rising or bounce increasing late in a run — classic signs of fatigue.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .card()
            }
        }
    }

    private func value(_ v: Double, _ name: String, _ decimals: Int) -> String {
        name == "Pace" ? fmt.mmss(v) : String(format: "%.\(decimals)f", v)
    }
}

struct SpeedMechanicsCard: View {
    let samples: [RunSample]
    @Environment(\.fmt) private var fmt

    var body: some View {
        let pts = samples.compactMap { s -> (Double, Double, Double?)? in
            guard let v = s.speed, v > 1.2, let c = s.cadence else { return nil }
            return (fmt.secondsPerUnit(v), c, s.stride)
        }
        if pts.count > 20 {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("How You Change Speed", subtitle: "Cadence at each pace")
                Chart(Array(pts.enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value("Pace", -p.0), y: .value("Cadence", p.1))
                        .foregroundStyle(Color.purple.opacity(0.55))
                        .symbolSize(16)
                }
                .chartXScale(domain: .automatic(includesZero: false))
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine()
                        AxisValueLabel { Text(fmt.mmss(-(v.as(Double.self) ?? 0))) }
                    }
                }
                .chartXAxisLabel("Pace (faster →)")
                .chartYAxisLabel("spm")
                .frame(height: 180)
                Text("A steep cloud means you speed up mostly by turning your legs over faster; a flat one means you lengthen your stride.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .card()
        }
    }
}

// MARK: Efficiency section

struct RunEfficiencySection: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    let data: RunAnalysisData
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        aerobicCard
        paceHRCard
        distributionCards
        trainingEffectCard
        performanceCard
        ComparisonCard(activity: activity, efficiencyFactor: data.efficiencyFactor)
    }

    @ViewBuilder private var aerobicCard: some View {
        if data.efficiencyFactor != nil || data.decoupling != nil {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Aerobic Efficiency")
                HStack {
                    if let ef = data.efficiencyFactor {
                        StatTile(label: "Efficiency Factor", value: String(format: "%.2f", ef), unit: "m/min/bpm")
                    }
                    if let dc = data.decoupling {
                        StatTile(label: "Decoupling", value: String(format: "%.1f", dc), unit: "%")
                    }
                }
                if let dc = data.decoupling {
                    Text(dc < 5 ? "Under 5%: your heart rate held steady against pace — your aerobic base handled this duration well."
                         : dc < 10 ? "5–10%: noticeable cardiac drift. Common in long or hot runs; more easy volume improves it."
                         : "Over 10%: heart rate rose a lot relative to pace — this run was beyond your current aerobic endurance, or conditions were tough.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if data.efficiencyTrend.count > 2 {
                    Chart {
                        RuleMark(y: .value("Baseline", 100))
                            .foregroundStyle(Color.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        ForEach(data.efficiencyTrend, id: \.t) { p in
                            LineMark(x: .value("Minute", p.t / 60), y: .value("Efficiency", p.v))
                                .foregroundStyle(Color.red)
                                .interpolationMethod(.catmullRom)
                            PointMark(x: .value("Minute", p.t / 60), y: .value("Efficiency", p.v))
                                .foregroundStyle(Color.red)
                                .symbolSize(14)
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxisLabel("minutes")
                    .chartYAxisLabel("% of early efficiency")
                    .frame(height: 150)
                }
            }
            .card()
        }
    }

    @ViewBuilder private var paceHRCard: some View {
        let pts = data.samples.compactMap { s -> (Double, Double, Double)? in
            guard s.t > 180, let v = s.speed, v > 1.2, let h = s.hr else { return nil }
            return (fmt.secondsPerUnit(v), h, s.t)
        }
        if pts.count > 20 {
            let total = max(pts.map(\.2).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Pace vs. Heart Rate", subtitle: "Each dot is a moment of your run")
                Chart(Array(pts.enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value("Pace", -p.0), y: .value("HR", p.1))
                        .foregroundStyle(Color(hue: 0.6 - 0.6 * p.2 / total, saturation: 0.8, brightness: 0.9))
                        .symbolSize(16)
                }
                .chartXScale(domain: .automatic(includesZero: false))
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine()
                        AxisValueLabel { Text(fmt.mmss(-(v.as(Double.self) ?? 0))) }
                    }
                }
                .chartXAxisLabel("Pace (faster →)")
                .frame(height: 190)
                HStack(spacing: 8) {
                    Text("Early")
                    LinearGradient(colors: [Color(hue: 0.6, saturation: 0.8, brightness: 0.9), Color(hue: 0.3, saturation: 0.8, brightness: 0.9), Color(hue: 0, saturation: 0.8, brightness: 0.9)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 6).clipShape(Capsule())
                    Text("Late")
                }
                .font(.caption).foregroundStyle(.secondary)
                Text("If late (red) dots sit higher than early (blue) dots at the same pace, your heart rate drifted upward.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .card()
        }
    }

    @ViewBuilder private var distributionCards: some View {
        if data.paceHistogram.count > 2 {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Pace Distribution", subtitle: "Minutes spent at each pace")
                Chart(data.paceHistogram, id: \.0) { b in
                    BarMark(x: .value("Pace", fmt.mmss(b.0)), y: .value("Minutes", b.1 / 60))
                        .foregroundStyle(Color.brand.gradient)
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks { _ in AxisValueLabel(orientation: .verticalReversed) }
                }
                .frame(height: 170)
            }
            .card()
        }
        if let hist = model.analyses[activity.id]?.hrHistogram, hist.count > 5 {
            let zones = model.zones
            let buckets = Dictionary(grouping: hist, by: { $0.key / 5 * 5 }).map { ($0.key, $0.value.reduce(0) { $0 + $1.value }) }
                .sorted { $0.0 < $1.0 }.filter { $0.1 > 10 }
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Heart Rate Distribution", subtitle: "Minutes in each 5 bpm range, colored by zone")
                Chart(buckets, id: \.0) { b in
                    BarMark(x: .value("BPM", b.0), y: .value("Minutes", b.1 / 60), width: .ratio(0.8))
                        .foregroundStyle(HRZones.colors[zones.zone(for: Double(b.0) + 2.5)])
                        .cornerRadius(2)
                }
                .chartXScale(domain: .automatic(includesZero: false))
                .frame(height: 160)
            }
            .card()
        }
    }

    @ViewBuilder private var trainingEffectCard: some View {
        if let effort = model.insights.effort[activity.id], let z = model.zoneSeconds(for: activity.id) {
            let day = Calendar.current.startOfDay(for: activity.start)
            let fitness = model.insights.fitness.first { $0.date >= day }?.fitness ?? 40
            let te = RunAnalysis.trainingEffect(trimp: effort, fitness: fitness)
            let total = max(1, z.reduce(0, +))
            let focus = [("Low Aerobic", (z[0] + z[1]) / total, Color.blue),
                         ("High Aerobic", (z[2] + z[3]) / total, Color.orange),
                         ("Anaerobic", z[4] / total, Color.purple)]
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Training Effect", subtitle: "Estimated from load relative to your fitness that day")
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.1f", te))
                        .scaledFont(40, weight: .bold, design: .rounded)
                        .foregroundStyle(te >= 4 ? Color.red : te >= 3 ? Color.orange : te >= 2 ? Color.green : Color.blue)
                    VStack(alignment: .leading) {
                        Text(RunAnalysis.trainingEffectLabel(te)).font(.headline)
                        Text("Relative Effort \(Int(effort)) · Fitness \(Int(fitness))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Load Focus").font(.subheadline.weight(.semibold))
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(focus, id: \.0) { f in
                            Rectangle().fill(f.2.gradient).frame(width: max(0, g.size.width * f.1 - 2))
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 12)
                HStack {
                    ForEach(focus, id: \.0) { f in
                        HStack(spacing: 4) {
                            Circle().fill(f.2).frame(width: 8, height: 8)
                            Text("\(f.0) \(Int((f.1 * 100).rounded()))%").font(.caption)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .card()
        }
    }

    @ViewBuilder private var performanceCard: some View {
        if let v = data.runVDOT {
            let best = max(v, data.bestEffortVDOT ?? 0)
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Performance Equivalent", subtitle: "What this run says about your race fitness")
                StatRow {
                    StatTile(label: "Run VDOT", value: String(format: "%.1f", v))
                    if let b = data.bestEffortVDOT { StatTile(label: "Best Effort VDOT", value: String(format: "%.1f", b)) }
                    if let overall = VDOTEstimate.current(model) { StatTile(label: "Your Current", value: String(format: "%.1f", overall.vdot)) }
                }
                let current = VDOTEstimate.current(model)?.vdot ?? best
                let intensity = best / max(current, 1)
                if intensity >= 0.93 {
                    Text("A near-race effort. As an all-out run it is equivalent to:")
                        .font(.caption).foregroundStyle(.secondary)
                    StatRow {
                        ForEach([("5K", 5000.0), ("10K", 10000.0), ("Half", 21097.5), ("Marathon", 42195.0)], id: \.0) { r in
                            StatTile(label: r.0, value: fmt.duration(RunningCalc.predictTime(distance: r.1, vdot: best)))
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Effort intensity").font(.subheadline)
                            Spacer()
                            Text("\(Int((intensity * 100).rounded()))% of race fitness").font(.subheadline.weight(.semibold))
                        }
                        ProgressView(value: min(1, intensity)).tint(intensity > 0.85 ? .orange : .green)
                        Text(intensity < 0.8 ? "An easy, aerobic effort — exactly what most of your running should be."
                             : "A moderate, steady effort — between easy and race pace.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .card()
        }
    }
}

struct ComparisonCard: View {
    let activity: ActivitySummary
    let efficiencyFactor: Double?
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    private typealias Row = (name: String, this: Double, typical: Double, format: (Double) -> String, higherIsBetter: Bool?)

    private var peers: [ActivitySummary] {
        model.activities.filter {
            $0.sport == .run && $0.id != activity.id && $0.hasDistance
                && $0.start > activity.start.addingTimeInterval(-90 * 86400) && $0.start <= activity.start.addingTimeInterval(86400)
                && abs($0.distance - activity.distance) / max(activity.distance, 1) < 0.3
        }
    }

    private func avg(_ list: [ActivitySummary], _ f: (ActivitySummary) -> Double?) -> Double? {
        let v = list.compactMap(f)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    private func rows(_ list: [ActivitySummary]) -> [Row] {
        let candidates: [(String, Double?, Double?, (Double) -> String, Bool?)] = [
            ("Pace", fmt.secondsPerUnit(activity.avgSpeed), avg(list) { fmt.secondsPerUnit($0.avgSpeed) }, { fmt.mmss($0) }, false),
            ("Avg HR", activity.avgHR, avg(list) { $0.avgHR }, { "\(Int($0))" }, false),
            ("Cadence", activity.avgCadence, avg(list) { $0.avgCadence }, { "\(Int($0))" }, true),
            ("Efficiency", efficiencyFactor, avg(list) { a in a.avgHR.map { a.avgSpeed * 60 / $0 } }, { String(format: "%.2f", $0) }, true),
            ("Rel. Effort", model.insights.effort[activity.id], avg(list) { model.insights.effort[$0.id] }, { "\(Int($0))" }, nil),
            ("Elevation", model.elevation(for: activity), avg(list) { model.elevation(for: $0) }, { fmt.elevation($0) }, nil),
        ]
        return candidates.compactMap { c in
            guard let a = c.1, let b = c.2 else { return nil }
            return (c.0, a, b, c.3, c.4)
        }
    }

    var body: some View {
        let list = peers
        if list.count >= 2 {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Compared to Similar Runs", subtitle: "\(list.count) runs of similar distance in the last 90 days")
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("This run"); Text("Typical"); Text("")
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(rows(list), id: \.name) { r in
                        let same = abs(r.this - r.typical) / max(abs(r.typical), 0.001) < 0.01
                        let higher = r.this > r.typical
                        let color: Color = same ? .secondary : r.higherIsBetter.map { $0 == higher ? Color.green : Color.orange } ?? .blue
                        GridRow {
                            Text(r.name).font(.subheadline)
                            Text(r.format(r.this)).fontWeight(.semibold)
                            Text(r.format(r.typical)).foregroundStyle(.secondary)
                            Image(systemName: same ? "equal.circle.fill" : higher ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                                .foregroundStyle(color)
                                .accessibilityLabel(same ? "About the same" : higher ? "Higher" : "Lower")
                                .accessibilityValue(color == .green ? "Better" : color == .orange ? "Worse" : "")
                        }
                        .font(.subheadline.monospacedDigit())
                    }
                }
                Text("Green = better than typical, orange = worse, blue = just different.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .card()
        }
    }
}

/// Entry point card shown on a run's detail page.
struct RunAnalysisLinkCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail

    var body: some View {
        NavigationLink {
            RunAnalysisView(activity: activity, detail: detail)
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Full Run Analysis").font(.headline)
                    Text("Synced charts on the map · detailed splits · intervals · climbs · running form · efficiency")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").accessibilityHidden(true).foregroundStyle(.tertiary)
            }
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }
}
