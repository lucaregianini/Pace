import SwiftUI
import Charts

struct VDOTEstimate {
    let vdot: Double
    let effort: EffortDefinition
    let entry: RecordEntry
    let recent: Bool

    @MainActor
    static func current(_ model: AppModel) -> VDOTEstimate? {
        func best(since: Date?) -> VDOTEstimate? {
            var out: VDOTEstimate?
            for def in Efforts.running where def.meters >= 1609 {
                for e in model.insights.bestEfforts[def.id] ?? [] where since == nil || e.date >= since! {
                    let v = RunningCalc.vdot(distance: def.meters, time: e.value)
                    if v > (out?.vdot ?? 0), v < 90 { out = VDOTEstimate(vdot: v, effort: def, entry: e, recent: since != nil) }
                }
            }
            return out
        }
        return best(since: Date().addingTimeInterval(-120 * 86400)) ?? best(since: nil)
    }
}

struct RecordsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    AnalysisStatusView()
                    EffortListCard(sport: .run, title: "Running Bests")
                    if let est = VDOTEstimate.current(model) {
                        NavigationLink(value: Route.racePredictor) { RacePredictorCard(estimate: est) }
                            .buttonStyle(.pressable)
                    }
                    EffortListCard(sport: .ride, title: "Cycling Bests")
                    PowerBestsCard()
                    AllTimeCard()
                    HealthTrendsCard()
                    RacesCard()
                    if model.activities.isEmpty {
                        EmptyStateView(symbol: "trophy", title: "No Records Yet", message: "Your personal records appear here as soon as your workouts are analyzed.")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle("Records")
            .activityDestinations()
        }
    }
}

struct RacePredictorCard: View {
    let estimate: VDOTEstimate
    @Environment(\.fmt) private var fmt

    var body: some View {
        let races: [(String, Double)] = [("5K", 5000), ("10K", 10000), ("Half", 21097.5), ("Marathon", 42195)]
        VStack(alignment: .leading, spacing: 16) {
            CardHeader(title: "Race Predictor", subtitle: "Based on your \(estimate.effort.name) from \(estimate.entry.date.formatted(date: .abbreviated, time: .omitted))") {
                Image(systemName: "chevron.right").accessibilityHidden(true).foregroundStyle(.tertiary)
            }
            HeroNumber(value: String(format: "%.1f", estimate.vdot), unit: "VDOT", size: 34)
            StatRow {
                ForEach(races, id: \.0) { r in
                    StatTile(label: r.0, value: fmt.duration(RunningCalc.predictTime(distance: r.1, vdot: estimate.vdot)))
                }
            }
        }
        .card()
    }
}

struct RacePredictorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        if let est = VDOTEstimate.current(model) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(format: "%.1f", est.vdot))
                            .scaledFont(56)
                        Text("Your VDOT is a running-specific fitness score from Jack Daniels' formula. It's derived from your fastest \(est.effort.name) (\(fmt.duration(est.entry.value))) \(est.recent ? "in the last 4 months" : "on record").")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
                Section("Predicted Race Times") {
                    ForEach(Efforts.running.filter { $0.meters >= 1609 }) { def in
                        let t = RunningCalc.predictTime(distance: def.meters, vdot: est.vdot)
                        HStack {
                            Text(def.name)
                            Spacer()
                            Text(fmt.pace(def.meters / t) + "/\(fmt.distLabel)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(fmt.duration(t)).font(.body.weight(.semibold).monospacedDigit()).frame(minWidth: 72, alignment: .trailing)
                        }
                    }
                }
                Section {
                    ForEach(RunningCalc.trainingPaces(vdot: est.vdot)) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(p.name).font(.headline)
                                Spacer()
                                Text("\(fmt.pace(p.fast))–\(fmt.pace(p.slow)) /\(fmt.distLabel)")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                            Text(p.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Training Paces")
                } footer: {
                    Text("Predictions assume proper training for the distance; longer races depend heavily on endurance.")
                }
                Section {
                    NavigationLink(value: Route.racePacing) {
                        Label("Race-Day Pacing Plan", systemImage: "flag.checkered")
                    }
                } footer: {
                    Text("Split-by-split targets for a goal time, adjusted for the hills on your course.")
                }
            }
            .navigationTitle("Race Predictor")
        }
    }
}

struct EffortListCard: View {
    let sport: Sport
    let title: String
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var showAll = false

    var body: some View {
        // Capture each record up front so a re-analysis emptying the list can't crash mid-render.
        let all = Efforts.definitions(for: sport).compactMap { d in model.insights.bestEfforts[d.id]?.first.map { (d, $0) } }
        let rows = showAll ? all : featured(all)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: title) {
                    if all.count > rows.count || showAll {
                        Button(showAll ? "Show Less" : "Show All") { withAnimation(.snappy) { showAll.toggle() } }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .padding(.vertical, -12)
                    }
                }
                ForEach(rows, id: \.0.id) { def, best in
                    NavigationLink(value: Route.bestEffort(def, sport)) {
                        HStack {
                            let ps = fmt.paceOrSpeed(def.meters / best.value, sport: sport)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(def.name).font(.headline)
                                Text("\(ps.0) \(ps.1) · \(best.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(fmt.duration(best.value))
                                .font(.title2.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                            Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    if def.id != rows.last?.0.id { Divider() }
                }
            }
            .card()
        }
    }

    /// The distances people compare; the rest sit behind Show All.
    private func featured(_ all: [(EffortDefinition, RecordEntry)]) -> [(EffortDefinition, RecordEntry)] {
        let key: [Double] = sport == .run ? [1609.344, 5000, 10000, 21097.5, 42195] : [20000, 40000, 50000, 100_000]
        let picked = all.filter { row in key.contains { abs($0 - row.0.meters) < 30 } }
        return picked.count >= 3 ? picked : Array(all.prefix(4))
    }
}

struct BestEffortHistoryView: View {
    let effort: EffortDefinition
    let sport: Sport
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var range = 0

    var body: some View {
        let all = model.insights.bestEfforts[effort.id] ?? []
        let cutoff: Date? = range == 0 ? nil : Calendar.current.date(byAdding: .month, value: -range, to: Date())
        let entries = all.filter { cutoff == nil || $0.date >= cutoff! }
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Range", selection: $range) {
                        Text("3M").tag(3); Text("6M").tag(6); Text("1Y").tag(12); Text("All").tag(0)
                    }
                    .pickerStyle(.segmented)
                    if let best = entries.first {
                        HeroNumber(value: fmt.duration(best.value), size: 56)
                            .accessibilityLabel("Best \(fmt.duration(best.value))")
                        StatRow {
                            StatTile(label: "Efforts", value: "\(entries.count)", large: true)
                            let median = entries[entries.count / 2]
                            StatTile(label: "Typical", value: fmt.duration(median.value), large: true)
                        }
                        EffortTrendChart(points: entries.map { ($0.date, $0.value) }, best: best.value)
                    }
                }
                .card()
                VStack(alignment: .leading, spacing: 12) {
                    CardHeader("Top Efforts")
                    ForEach(Array(entries.prefix(15).enumerated()), id: \.element.id) { i, e in
                        if let a = model.activity(e.activityID) {
                            NavigationLink(value: a) {
                                HStack {
                                    Group {
                                        if i < 3 { RankBadge(rank: i + 1) } else { Text("\(i + 1)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
                                    }
                                    .frame(minWidth: 56, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(model.title(for: a)).font(.subheadline).lineLimit(1)
                                        Text(e.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(fmt.duration(e.value)).font(.subheadline.weight(.semibold).monospacedDigit())
                                    Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption).foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            Divider()
                        }
                    }
                }
                .card()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.pageBackground)
        .navigationTitle(effort.name)
    }
}

struct PowerBestsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let all = model.insights.powerBests, recent = model.insights.powerBests90
        if all.count > 2 {
            let durations = Efforts.powerDurations.filter { all[$0] != nil }
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Power Curve", subtitle: "All-time vs. last 90 days")
                Chart {
                    ForEach(durations, id: \.self) { d in
                        LineMark(x: .value("Duration", Double(d)), y: .value("Watts", all[d]!.value), series: .value("Range", "All time"))
                            .foregroundStyle(Color.brand)
                            .interpolationMethod(.monotone)
                        if let r = recent[d] {
                            LineMark(x: .value("Duration", Double(d)), y: .value("Watts", r.value), series: .value("Range", "90 days"))
                                .foregroundStyle(Color.secondary)
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                                .interpolationMethod(.monotone)
                        }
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
                StatRow {
                    ForEach([5, 60, 300, 1200], id: \.self) { d in
                        StatTile(label: Efforts.durationLabel(d), value: all[d].map { "\(Int($0.value))" } ?? "–", unit: "W")
                    }
                }
                if let ftp = all[1200]?.value {
                    Text("Estimated FTP: \(Int(ftp * 0.95)) W (95% of your best 20-minute power)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .card()
        }
    }
}

struct AllTimeCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let rows = records
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("All-Time Bests")
                ForEach(rows, id: \.0) { r in
                    NavigationLink(value: r.2) {
                        HStack(spacing: 12) {
                            Image(systemName: r.3).foregroundStyle(.secondary).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.0).font(.subheadline)
                                Text(r.2.start.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(r.1).font(.subheadline.weight(.semibold).monospacedDigit())
                            Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    if r.0 != rows.last?.0 { Divider() }
                }
            }
            .card()
        }
    }

    private var records: [(String, String, ActivitySummary, String)] {
        var out: [(String, String, ActivitySummary, String)] = []
        let acts = model.activities
        for sport in [Sport.run, .ride, .walk, .hike, .swim] {
            if let a = acts.filter({ $0.sport == sport }).max(by: { $0.distance < $1.distance }), a.hasDistance {
                out.append(("Longest \(sport.name)", fmt.distanceWithUnit(a.distance), a, "arrow.left.and.right"))
            }
        }
        if let a = acts.max(by: { (model.elevation(for: $0) ?? 0) < (model.elevation(for: $1) ?? 0) }), let e = model.elevation(for: a), e > 0 {
            out.append(("Biggest Climb", fmt.elevationWithUnit(e), a, "mountain.2.fill"))
        }
        if let a = acts.max(by: { $0.movingTime < $1.movingTime }) {
            out.append(("Longest Workout", fmt.duration(a.movingTime), a, "clock.fill"))
        }
        if let (id, e) = model.insights.effort.max(by: { $0.value < $1.value }), let a = model.activity(id) {
            out.append(("Highest Relative Effort", "\(Int(e))", a, "flame.fill"))
        }
        if let a = acts.max(by: { ($0.energy ?? 0) < ($1.energy ?? 0) }), let kcal = a.energy {
            out.append(("Most Calories", "\(Int(kcal)) kcal", a, "bolt.heart.fill"))
        }
        return out
    }
}

struct RacesCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let races = model.activities.filter { model.annotation(for: $0.id).tag == .race }
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Races", subtitle: races.isEmpty ? "Tag an activity as a Race (Edit Activity) to build your race history." : "\(races.count) races")
            ForEach(races.prefix(10)) { a in
                NavigationLink(value: a) { CompactActivityRow(activity: a) }
                    .buttonStyle(.pressable)
                if a.id != races.prefix(10).last?.id { Divider() }
            }
        }
        .card()
    }
}
