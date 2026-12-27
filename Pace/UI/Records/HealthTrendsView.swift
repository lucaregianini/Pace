import SwiftUI
import Charts

enum TrendKind: String, CaseIterable, Identifiable {
    case vo2, restingHR, hrv, weight
    var id: String { rawValue }

    var title: String {
        switch self {
        case .vo2: "Cardio Fitness"
        case .restingHR: "Resting Heart Rate"
        case .hrv: "Heart Rate Variability"
        case .weight: "Weight"
        }
    }

    var unit: String {
        switch self {
        case .vo2: "VO₂max"
        case .restingHR: "bpm"
        case .hrv: "ms"
        case .weight: "kg"
        }
    }

    var symbol: String {
        switch self {
        case .vo2: "lungs.fill"
        case .restingHR: "heart.fill"
        case .hrv: "waveform.path.ecg"
        case .weight: "scalemass.fill"
        }
    }

    var color: Color {
        switch self {
        case .vo2: .green
        case .restingHR: .red
        case .hrv: .cyan
        case .weight: .purple
        }
    }

    var explanation: String {
        switch self {
        case .vo2: "VO₂max estimated by Apple Watch during outdoor walks, runs and hikes. Higher means better aerobic fitness."
        case .restingHR: "Your lowest heart rate at rest. A falling trend usually reflects improving fitness; a sudden rise can signal fatigue or illness."
        case .hrv: "Variation between heartbeats (SDNN). Higher values relative to your own baseline generally mean you're well recovered."
        case .weight: "Body weight logged in Apple Health."
        }
    }

    func values(_ t: HealthTrends) -> [DatedValue] {
        switch self {
        case .vo2: t.vo2Max
        case .restingHR: t.restingHR
        case .hrv: t.hrv
        case .weight: t.weight
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .vo2, .weight: String(format: "%.1f", v)
        default: "\(Int(v.rounded()))"
        }
    }
}

struct HealthTrendsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kinds = TrendKind.allCases.filter { !$0.values(model.trends).isEmpty }
        if !kinds.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Health Trends").font(.title3.weight(.semibold)).padding(.horizontal, 4).padding(.top, 8)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(kinds) { k in
                        NavigationLink(value: Route.healthTrend(k)) { TrendTile(kind: k, values: k.values(model.trends)) }
                            .buttonStyle(.pressable)
                    }
                }
            }
        }
    }
}

struct TrendTile: View {
    let kind: TrendKind
    let values: [DatedValue]

    var body: some View {
        let recent = values.suffix(90)
        let latest = values.last?.value ?? 0
        VStack(alignment: .leading, spacing: 8) {
            Label(kind.title, systemImage: kind.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(kind.format(latest)).font(.title2.weight(.bold)).fontDesign(.rounded)
                Text(kind.unit).font(.caption2).foregroundStyle(.secondary)
            }
            Chart(Array(recent)) { v in
                LineMark(x: .value("Date", v.date), y: .value("Value", v.value))
                    .foregroundStyle(kind.color)
                    .interpolationMethod(.catmullRom)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 36)
        }
        .card()
    }
}

struct HealthTrendDetailView: View {
    let kind: TrendKind
    @Environment(AppModel.self) private var model
    @State private var months = 6
    @State private var selected: Date?

    var body: some View {
        let cutoff = Calendar.current.date(byAdding: .month, value: -months, to: Date()) ?? Date()
        let values = kind.values(model.trends).filter { $0.date >= cutoff }
        let weekly = weeklyAverage(values)
        let sel = selected.flatMap { d in values.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Range", selection: $months) {
                        Text("1M").tag(1); Text("3M").tag(3); Text("6M").tag(6); Text("1Y").tag(12); Text("2Y").tag(24)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        if let sel {
                            StatTile(label: sel.date.formatted(date: .abbreviated, time: .omitted), value: kind.format(sel.value), unit: kind.unit, large: true)
                        } else {
                            HeroNumber(value: kind.format(values.last?.value ?? 0), unit: kind.unit)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel("Latest \(kind.format(values.last?.value ?? 0)) \(kind.unit)")
                            StatTile(label: "Average", value: kind.format(values.map(\.value).reduce(0, +) / Double(max(1, values.count))))
                                .fixedSize()
                            if let first = weekly.first, let last = weekly.last {
                                let d = last.value - first.value
                                StatTile(label: "Change", value: (d >= 0 ? "+" : "") + kind.format(d))
                                    .fixedSize()
                            }
                        }
                    }
                    .frame(minHeight: 56)
                    Chart {
                        ForEach(values) { v in
                            PointMark(x: .value("Date", v.date), y: .value("Value", v.value))
                                .foregroundStyle(kind.color.opacity(0.3))
                                .symbolSize(14)
                        }
                        ForEach(weekly) { v in
                            LineMark(x: .value("Date", v.date), y: .value("Weekly", v.value))
                                .foregroundStyle(kind.color)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                                .interpolationMethod(.catmullRom)
                        }
                        if let sel {
                            RuleMark(x: .value("Date", sel.date)).foregroundStyle(Color.primary.opacity(0.3))
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXSelection(value: $selected)
                    .frame(height: 240)
                    Text(kind.explanation).font(.footnote).foregroundStyle(.secondary)
                }
                .card()
            }
            .padding(.horizontal, 16)
        }
        .background(Color.pageBackground)
        .navigationTitle(kind.title)
    }

    private func weeklyAverage(_ values: [DatedValue]) -> [DatedValue] {
        let cal = Calendar.current
        var buckets: [Date: [Double]] = [:]
        for v in values {
            if let w = cal.dateInterval(of: .weekOfYear, for: v.date)?.start { buckets[w, default: []].append(v.value) }
        }
        return buckets.map { DatedValue(date: $0.key.addingTimeInterval(3.5 * 86400), value: $0.value.reduce(0, +) / Double($0.value.count)) }
            .sorted { $0.date < $1.date }
    }
}
