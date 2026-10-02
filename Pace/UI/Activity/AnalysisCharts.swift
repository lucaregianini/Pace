import SwiftUI
import Charts

enum ChartMetric: String, CaseIterable, Identifiable {
    case pace, heartRate, elevation, cadence, power, stride, verticalOscillation, groundContact
    var id: String { rawValue }

    func name(_ sport: Sport) -> String {
        switch self {
        case .pace: sport.usesPace ? "Pace" : "Speed"
        case .heartRate: "Heart Rate"
        case .elevation: "Elevation"
        case .cadence: "Cadence"
        case .power: "Power"
        case .stride: "Stride"
        case .verticalOscillation: "Vert. Osc."
        case .groundContact: "Ground Contact"
        }
    }

    var color: Color {
        switch self {
        case .pace: .brand
        case .heartRate: .red
        case .elevation: .green
        case .cadence: .purple
        case .power: .yellow
        case .stride: .teal
        case .verticalOscillation: .indigo
        case .groundContact: .mint
        }
    }
}

struct ChartPoint: Identifiable {
    let x: Double
    let y: Double
    var id: Double { x }
}

struct AnalysisChartsCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(\.fmt) private var fmt
    @State private var metric: ChartMetric = .pace
    @State private var byDistance = true
    @State private var selectedX: Double?

    private var available: [ChartMetric] {
        ChartMetric.allCases.filter { series(for: $0).count > 5 }
    }

    var body: some View {
        let metrics = available
        if !metrics.isEmpty {
            let current = metrics.contains(metric) ? metric : metrics[0]
            let useDistance = byDistance && detail.distance.count > 1
            let points = chartPoints(current, distance: useDistance)
            let ys = points.map(\.y)
            let lo = ys.min() ?? 0, hi = ys.max() ?? 1
            let pad = max((hi - lo) * 0.12, 0.5)
            let domain = (lo - pad)...(hi + pad)
            let selected = selectedX.flatMap { x in points.min { abs($0.x - x) < abs($1.x - x) } }

            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: "Analysis") {
                    if detail.distance.count > 1 {
                        Picker("X axis", selection: $byDistance) {
                            Text("By Distance").tag(true)
                            Text("By Time").tag(false)
                        }
                        .pickerStyle(.menu)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(metrics) { m in
                            Button {
                                withAnimation(.snappy) { metric = m; selectedX = nil }
                            } label: {
                                Text(m.name(activity.sport))
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 32)
                                    .foregroundStyle(m == current ? Color.white : Color.primary)
                                    .background(m == current ? AnyShapeStyle(m.color) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Capsule())
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    if let selected {
                        Text(label(selected.y, current)).font(.title3.weight(.bold)).monospacedDigit()
                        Text(unit(current)).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(useDistance ? "\(String(format: "%.2f", selected.x)) \(fmt.distLabel)" : fmt.duration(selected.x * 60))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
                        let avg = ys.isEmpty ? 0 : ys.reduce(0, +) / Double(ys.count)
                        StatTile(label: "Average", value: label(avg, current), unit: unit(current))
                        StatTile(label: current == .pace && activity.sport.usesPace ? "Fastest" : "Max",
                                 value: label(hi, current), unit: unit(current))
                        StatTile(label: current == .pace && activity.sport.usesPace ? "Slowest" : "Min",
                                 value: label(lo, current), unit: unit(current))
                    }
                }
                .frame(minHeight: 44)

                Chart {
                    ForEach(points) { p in
                        AreaMark(x: .value("X", p.x), yStart: .value("Base", domain.lowerBound), yEnd: .value("Y", p.y))
                            .foregroundStyle(LinearGradient(colors: [current.color.opacity(0.35), current.color.opacity(0.02)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("X", p.x), y: .value("Y", p.y))
                            .foregroundStyle(current.color)
                            .lineStyle(StrokeStyle(lineWidth: 1.8))
                            .interpolationMethod(.monotone)
                    }
                    if let selected {
                        RuleMark(x: .value("X", selected.x))
                            .foregroundStyle(Color.primary.opacity(0.4))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                        PointMark(x: .value("X", selected.x), y: .value("Y", selected.y))
                            .foregroundStyle(current.color)
                            .symbolSize(60)
                    }
                }
                .chartYScale(domain: domain)
                .chartXScale(domain: (points.first?.x ?? 0)...(points.last?.x ?? 1))
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine()
                        AxisValueLabel { Text(label(v.as(Double.self) ?? 0, current)) }
                    }
                }
                .chartXSelection(value: $selectedX)
                .frame(height: 200)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(current.name(activity.sport)) chart")
                .accessibilityValue("Average \(label(ys.isEmpty ? 0 : ys.reduce(0, +) / Double(ys.count), current)) \(unit(current)), range \(label(lo, current)) to \(label(hi, current))")
                .animation(.snappy, value: current)
            }
            .card()
        }
    }

    // MARK: Data

    private func series(for m: ChartMetric) -> [TimedValue] {
        switch m {
        case .pace: detail.speed.filter { $0.v > 0.3 }
        case .heartRate: detail.heartRate
        case .elevation: activity.isIndoor ? [] : Analyzer.altitudeSeries(detail)
        case .cadence: detail.cadence.filter { $0.v > 0 }
        case .power: detail.power
        case .stride: detail.strideLength
        case .verticalOscillation: detail.verticalOscillation
        case .groundContact: detail.groundContactTime
        }
    }

    private func chartPoints(_ m: ChartMetric, distance: Bool) -> [ChartPoint] {
        var s = series(for: m)
        let window: Double = switch m {
        case .pace: 15
        case .elevation: 20
        case .power, .cadence: 20
        default: 8
        }
        s = SeriesMath.smoothed(s, window: window)
        s = SeriesMath.downsample(s, maxPoints: 320)
        var values = s.map { transform($0.v, m) }
        if m == .pace && activity.sport.usesPace, let med = SeriesMath.percentile(values, 0.5) {
            // Clamp walking breaks so the chart stays readable (values are negative seconds).
            values = values.map { max($0, med * 1.8) }
        }
        return zip(s, values).compactMap { tv, y in
            let x = distance ? (SeriesMath.value(detail.distance, at: tv.t) ?? 0) / fmt.distUnit : tv.t / 60
            return y.isFinite ? ChartPoint(x: x, y: y) : nil
        }
    }

    /// Pace is plotted as negative seconds so faster is higher on the chart.
    private func transform(_ v: Double, _ m: ChartMetric) -> Double {
        switch m {
        case .pace: activity.sport.usesPace ? -fmt.secondsPerUnit(v) : fmt.speedValue(v)
        case .elevation: fmt.elevationValue(v)
        case .stride: fmt.isMetric ? v : v * 3.28084
        default: v
        }
    }

    private func label(_ y: Double, _ m: ChartMetric) -> String {
        switch m {
        case .pace: activity.sport.usesPace ? fmt.mmss(-y) : String(format: "%.1f", y)
        case .stride: String(format: "%.2f", y)
        case .verticalOscillation: String(format: "%.1f", y)
        default: "\(Int(y.rounded()))"
        }
    }

    private func unit(_ m: ChartMetric) -> String {
        switch m {
        case .pace: activity.sport.usesPace ? "/\(fmt.distLabel)" : fmt.speedLabel
        case .heartRate: "bpm"
        case .elevation: fmt.elevLabel
        case .cadence: activity.sport == .ride ? "rpm" : "spm"
        case .power: "W"
        case .stride: fmt.isMetric ? "m" : "ft"
        case .verticalOscillation: "cm"
        case .groundContact: "ms"
        }
    }
}
