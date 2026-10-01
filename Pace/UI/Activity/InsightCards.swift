import SwiftUI

struct ActivityInsightsCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let items = ActivityInsights.build(activity: activity, detail: detail, model: model, fmt: fmt)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Insights", subtitle: "Generated on your iPhone")
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: item.symbol)
                            .font(.title3)
                            .foregroundStyle(item.color)
                            .frame(width: 28)
                        Text(item.text)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .card()
        }
    }
}

struct PaceZonesCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        if activity.sport == .run, let est = VDOTEstimate.current(model), detail.speed.count > 20 {
            let threshold = PaceZones.thresholdSpeed(vdot: est.vdot)
            let secs = PaceZones.seconds(speed: detail.speed, threshold: threshold)
            let total = max(1, secs.reduce(0, +))
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Pace Zones", subtitle: "Threshold pace \(fmt.pace(threshold))/\(fmt.distLabel) (VDOT \(String(format: "%.1f", est.vdot)))")
                ForEach((0..<6).reversed(), id: \.self) { z in
                    HStack(spacing: 10) {
                        Text("Z\(z + 1)").font(.caption.weight(.bold)).frame(width: 24, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(PaceZones.names[z]).font(.caption)
                                Text(range(z, threshold)).font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Text(fmt.durationShort(secs[z])).font(.caption.monospacedDigit())
                                Text("\(Int((secs[z] / total * 100).rounded()))%")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .frame(width: 36, alignment: .trailing)
                            }
                            GeometryReader { g in
                                Capsule().fill(PaceZones.colors[z].gradient)
                                    .frame(width: max(4, g.size.width * secs[z] / total))
                            }
                            .frame(height: 6)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        }
    }

    private func range(_ z: Int, _ t: Double) -> String {
        let f = PaceZones.fractions
        if z == 0 { return "> \(fmt.pace(t * f[0]))" }
        if z == 5 { return "< \(fmt.pace(t * f[4]))" }
        return "\(fmt.pace(t * f[z]))–\(fmt.pace(t * f[z - 1]))"
    }
}
