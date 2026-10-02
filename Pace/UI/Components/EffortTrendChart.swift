import SwiftUI
import Charts

/// Times (seconds) plotted over dates, faster = higher, with a PR line.
struct EffortTrendChart: View {
    let points: [(Date, Double)]
    var best: Double?
    @Environment(\.fmt) private var fmt

    var body: some View {
        let sorted = points.sorted { $0.0 < $1.0 }
        Chart {
            ForEach(Array(sorted.enumerated()), id: \.offset) { _, p in
                PointMark(x: .value("Date", p.0), y: .value("Time", -p.1))
                    .foregroundStyle(p.1 == best ? Color.brandDeep : Color.brand.opacity(0.75))
                    .symbolSize(p.1 == best ? 90 : 35)
            }
            if sorted.count > 2 {
                ForEach(Array(sorted.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Date", p.0), y: .value("Time", -p.1))
                        .foregroundStyle(Color.brand.opacity(0.25))
                        .interpolationMethod(.monotone)
                }
            }
            if let best {
                RuleMark(y: .value("PR", -best))
                    .foregroundStyle(Color.brandDeep.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { Text(fmt.mmss(-(v.as(Double.self) ?? 0))) }
            }
        }
        .frame(height: 170)
    }
}
