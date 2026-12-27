import Charts
import SwiftUI

// MARK: Race-day pacing

struct RacePacingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var race = RaceDistance.all[1]
    @State private var h = 0
    @State private var m = 25
    @State private var s = 0
    @State private var strategy: RacePacing.Strategy = .even
    @State private var courseID: UUID?
    @State private var profile: [RunSample]?
    @State private var loadedRace = false

    var body: some View {
        let target = Double(h * 3600 + m * 60 + s)
        let unit = fmt.isMetric ? 1000.0 : 1609.344
        let splits = RacePacing.plan(distance: race.meters, target: target, unit: unit, strategy: strategy, course: profile)
        let courses = model.activities.filter {
            $0.sport == .run && !$0.isIndoor && $0.distance > race.meters * 0.85 && $0.distance < race.meters * 1.3
        }.prefix(25)
        List {
            Section {
                Picker("Distance", selection: $race) {
                    ForEach(RaceDistance.all) { Text($0.id == "half" ? "Half" : $0.id == "marathon" ? "Full" : $0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack(spacing: 0) {
                    wheel("h", $h, 0...6); wheel("m", $m, 0...59); wheel("s", $s, 0...59)
                }
                .frame(height: 110)
                LabeledContent("Average pace", value: target > 0 ? "\(fmt.pace(race.meters / target)) /\(fmt.distLabel)" : "–")
            } header: {
                Text("Goal")
            }

            Section {
                Picker("Strategy", selection: $strategy) {
                    ForEach(RacePacing.Strategy.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Course", selection: $courseID) {
                    Text("Flat").tag(UUID?.none)
                    ForEach(Array(courses)) { a in
                        Text("\(model.title(for: a)) · \(a.start.formatted(date: .abbreviated, time: .omitted))").tag(Optional(a.id))
                    }
                }
            } header: {
                Text("Strategy")
            } footer: {
                Text(strategy.detail + " Pick a past run on the race course (or a similar one) to adjust each split for its hills.")
            }

            if let profile, profile.contains(where: { $0.alt != nil }) {
                Section("Course Profile") {
                    Chart(profile.filter { $0.alt != nil }) { p in
                        AreaMark(x: .value("Distance", p.x / unit), y: .value("Elevation", p.alt ?? 0))
                            .foregroundStyle(Color.brand.opacity(0.25))
                        LineMark(x: .value("Distance", p.x / unit), y: .value("Elevation", p.alt ?? 0))
                            .foregroundStyle(Color.brand)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 110)
                }
            }

            Section {
                ForEach(splits) { sp in
                    HStack {
                        Text(sp.length < unit * 0.99 ? fmt.shortDistance(Double(sp.id) * unit + sp.length) : "\(sp.id + 1)")
                            .font(.subheadline.weight(.semibold)).frame(width: 56, alignment: .leading)
                        if abs(sp.grade) >= 0.01 {
                            Image(systemName: sp.grade > 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.caption).foregroundStyle(sp.grade > 0 ? .orange : .blue)
                                .accessibilityLabel(sp.grade > 0 ? "Uphill" : "Downhill")
                        }
                        Spacer()
                        Text("\(Coach.clock(sp.pace)) /\(fmt.distLabel)").font(.subheadline.monospacedDigit())
                        Text(Coach.clock(sp.elapsed)).font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(width: 76, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                HStack { Text("Split"); Spacer(); Text("Pace"); Text("Elapsed").frame(width: 76, alignment: .trailing) }
            } footer: {
                Text("Hills are converted with grade-adjusted pace, so every split is the same effort.")
            }
        }
        .navigationTitle("Race Pacing")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loadedRace { loadedRace = true; preset() } }
        .onChange(of: race) { _, r in setTime(defaultTime(for: r)) }
        .task(id: courseID) {
            guard let id = courseID, let a = model.activity(id), let d = await model.detail(for: a) else { profile = nil; return }
            profile = RunAnalysis.samples(d)
        }
    }

    private func preset() {
        if let plan = model.user.plan, plan.planKind != .cycling,
           let r = RaceDistance.all.first(where: { abs($0.meters - plan.goal.distance) < 1 }) {
            race = r
            setTime(plan.goal.targetTime ?? defaultTime(for: r))
        } else {
            setTime(defaultTime(for: race))
        }
    }

    private func defaultTime(for r: RaceDistance) -> Double {
        RunningCalc.predictTime(distance: r.meters, vdot: Coach.assess(model).vdot)
    }

    private func setTime(_ t: Double) {
        let i = Int(t.rounded())
        h = i / 3600; m = i % 3600 / 60; s = i % 60
    }

    private func wheel(_ unit: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        Picker(unit, selection: value) {
            ForEach(Array(range), id: \.self) { Text("\($0) \(unit)").tag($0) }
        }
        .pickerStyle(.wheel)
    }
}

// MARK: Post-race report

struct RaceReportCard: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        if let r = Coach.raceReport(activity, detail: detail, model: model, units: fmt.isMetric ? 1000 : 1609.344) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: r.isPR ? "trophy.fill" : "flag.checkered")
                        .font(.title2).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background((r.isPR ? Color.yellow : Color.brand).gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Race Report").font(.caption).foregroundStyle(.secondary)
                        Text("\(r.name) · \(Coach.clock(r.time))").font(.title3.weight(.bold))
                    }
                }
                StatRow {
                    if let g = r.goal { StatTile(label: "vs Goal", value: (r.time <= g ? "−" : "+") + Coach.clock(abs(r.time - g))) }
                    if let p = r.previousBest { StatTile(label: "vs Best", value: (r.time <= p ? "−" : "+") + Coach.clock(abs(r.time - p))) }
                    if let f = r.firstHalf, let s = r.secondHalf {
                        StatTile(label: "Halves", value: "\(Coach.clock(f)) / \(Coach.clock(s))")
                    }
                    StatTile(label: "VDOT", value: String(format: "%.1f", r.vdot))
                }
                ForEach(r.highlights, id: \.self) { line in
                    Label(line, systemImage: "checkmark.seal.fill").font(.subheadline)
                }
                if let fast = r.fastestSplit, let slow = r.slowestSplit, fast.0 != slow.0 {
                    Text("Fastest \(fmt.distLabel) \(fast.0): \(Coach.clock(fast.1)) · slowest \(fmt.distLabel) \(slow.0): \(Coach.clock(slow.1))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Equivalent Performances").font(.subheadline.weight(.semibold))
                    ForEach(r.equivalents, id: \.0) { name, t in
                        LabeledContent(name, value: Coach.clock(t)).font(.subheadline)
                    }
                }
            }
            .card()
        }
    }
}

// MARK: Weekly review

struct WeekInReviewCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let cal = Calendar.current
        // Early in the week, look back at last week; otherwise this week so far.
        let showLast = (cal.dateComponents([.day], from: cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date(), to: Date()).day ?? 0) < 1
        let date = showLast ? cal.date(byAdding: .weekOfYear, value: -1, to: Date())! : Date()
        if let r = Coach.weekReview(model, containing: date) {
            NavigationLink(value: Route.weeklyReview(date)) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(showLast ? "Last Week in Review" : "This Week So Far", systemImage: "calendar.badge.checkmark")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    Text(r.headline).font(.title3.weight(.semibold)).multilineTextAlignment(.leading)
                    StatRow {
                        StatTile(label: "Distance", value: fmt.distance(r.runDistance + r.rideDistance, decimals: 1), unit: fmt.distLabel)
                        StatTile(label: "Time", value: fmt.durationShort(r.time))
                        StatTile(label: "Workouts", value: "\(r.activities.count)")
                        StatTile(label: "PRs", value: "\(r.prs.count)")
                    }
                }
                .card()
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
        }
    }
}

struct WeeklyReviewView: View {
    @State var date: Date
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let cal = Calendar.current
        ScrollView {
            VStack(spacing: 16) {
                if let r = Coach.weekReview(model, containing: date) {
                    weekHeader(r)
                    totals(r)
                    if !r.prs.isEmpty || r.longest != nil { highlights(r) }
                    nextWeek(r)
                    if !r.activities.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            CardHeader("Workouts")
                            ForEach(r.activities.sorted { $0.start < $1.start }) { a in
                                NavigationLink(value: a) { CompactActivityRow(activity: a) }.buttonStyle(.pressable)
                            }
                        }
                        .card()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.pageBackground)
        .navigationTitle("Week in Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Previous Week", systemImage: "chevron.left") { date = cal.date(byAdding: .weekOfYear, value: -1, to: date)! }
                Button("Next Week", systemImage: "chevron.right") { date = cal.date(byAdding: .weekOfYear, value: 1, to: date)! }
                    .disabled(cal.dateInterval(of: .weekOfYear, for: date)?.contains(Date()) ?? false)
            }
        }
    }

    private func weekHeader(_ r: WeekReview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(r.start.formatted(.dateTime.month().day())) – \(r.end.addingTimeInterval(-1).formatted(.dateTime.month().day()))")
                .font(.footnote).foregroundStyle(.secondary)
            Text(r.headline).scaledFont(28)
            if let f = r.formChange {
                Text("Form \(Coach.signed(f.0)) → \(Coach.signed(f.1))").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func totals(_ r: WeekReview) -> some View {
        func delta(_ v: Double, _ avg: Double) -> String? {
            guard avg > 0 else { return nil }
            let p = Int(((v / avg - 1) * 100).rounded())
            return p == 0 ? "same as usual" : "\(p > 0 ? "+" : "")\(p)% vs 4-wk avg"
        }
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader("Totals")
            StatRow {
                StatTile(label: "Running", value: fmt.distance(r.runDistance, decimals: 1), unit: fmt.distLabel)
                StatTile(label: "Time", value: fmt.durationShort(r.time))
                StatTile(label: "Elevation", value: fmt.elevation(r.elevation), unit: fmt.elevLabel)
                StatTile(label: "Load", value: "\(Int(r.load))")
            }
            VStack(alignment: .leading, spacing: 4) {
                if let d = delta(r.runDistance, r.avgRunDistance4) { Text("Running distance \(d)") }
                if let d = delta(r.load, r.avgLoad4) { Text("Training load \(d)") }
                if let p = r.plan { Text("Plan: \(p.done) of \(p.due) sessions done") }
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }

    private func highlights(_ r: WeekReview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Highlights")
            ForEach(r.prs, id: \.0.id) { d, e in
                Label("New \(d.name) PR: \(fmt.duration(e.value))", systemImage: "trophy.fill").font(.subheadline)
            }
            if let l = r.longest {
                Label("Longest: \(model.title(for: l)), \(fmt.distanceWithUnit(l.distance, decimals: 1))", systemImage: "road.lanes").font(.subheadline)
            }
            if let h = r.hardest, let e = model.insights.effort[h.id] {
                Label("Hardest: \(model.title(for: h)), Relative Effort \(Int(e))", systemImage: "flame.fill").font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func nextWeek(_ r: WeekReview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader("Next Week")
            ForEach(r.nextWeek, id: \.self) { Label($0, systemImage: "arrow.right.circle").font(.subheadline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: Shoe rotation

struct ShoeStats: Identifiable {
    let gear: Gear
    let runs: Int
    let distance: Double
    let share: Double
    let avgSpeed: Double?
    let avgHR: Double?
    /// Speed per heartbeat relative to your overall average (1 = same).
    let efficiency: Double?
    let hardShare: Double
    let longShare: Double
    let wear: Double
    var id: UUID { gear.id }
}

extension Coach {
    @MainActor
    static func shoeStats(_ model: AppModel, days: Int = 180) -> [ShoeStats] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        let runs = model.activities.filter { $0.sport == .run && $0.start > cutoff && $0.hasDistance }
        let shoes = model.user.gear.filter { $0.kind == .shoes && !$0.isRetired }
        guard !shoes.isEmpty, !runs.isEmpty else { return [] }
        func ratio(_ list: [ActivitySummary]) -> Double? {
            let pairs = list.compactMap { a in a.avgHR.map { (a.avgSpeed, $0, a.movingTime) } }
            let w = pairs.reduce(0) { $0 + $1.2 }
            return w > 0 ? pairs.reduce(0) { $0 + $1.0 / $1.1 * $1.2 } / w : nil
        }
        let overall = ratio(runs)
        let typical = SeriesMath.percentile(runs.map(\.distance), 0.5) ?? 5000
        let total = runs.reduce(0) { $0 + $1.distance }
        return shoes.map { g in
            let mine = runs.filter { model.gear(for: $0)?.id == g.id }
            let dist = mine.reduce(0) { $0 + $1.distance }, time = mine.reduce(0) { $0 + $1.movingTime }
            let hard = mine.filter { a in
                let tag = model.annotation(for: a.id).tag
                return tag == .race || tag == .workout || (model.insights.effort[a.id].map { $0 / (a.movingTime / 3600) > 95 } ?? false)
            }
            let long = mine.filter { $0.distance >= typical * 1.35 }
            let hrPairs = mine.compactMap { a in a.avgHR.map { ($0, a.movingTime) } }
            let hrW = hrPairs.reduce(0) { $0 + $1.1 }
            return ShoeStats(gear: g, runs: mine.count, distance: dist, share: total > 0 ? dist / total : 0,
                             avgSpeed: time > 0 ? dist / time : nil,
                             avgHR: hrW > 0 ? hrPairs.reduce(0) { $0 + $1.0 * $1.1 } / hrW : nil,
                             efficiency: ratio(mine).flatMap { r in overall.map { r / $0 } },
                             hardShare: mine.isEmpty ? 0 : Double(hard.count) / Double(mine.count),
                             longShare: mine.isEmpty ? 0 : Double(long.count) / Double(mine.count),
                             wear: model.distance(of: g) / max(1, g.retireDistance))
        }
        .sorted { $0.distance > $1.distance }
    }

    @MainActor
    static func shoeInsights(_ stats: [ShoeStats], fmt: Fmt) -> [String] {
        let used = stats.filter { $0.runs >= 2 }
        var out: [String] = []
        if let top = used.first, top.share > 0.8, used.count == 1 || stats.count == 1 {
            out.append("\(top.gear.name) carries \(Int(top.share * 100))% of your running. Rotating two pairs spreads the wear and varies the load on your legs.")
        }
        if let fast = used.filter({ $0.avgSpeed != nil }).max(by: { ($0.avgSpeed ?? 0) < ($1.avgSpeed ?? 0) }), used.count > 1 {
            out.append("Fastest: \(fast.gear.name) (\(fmt.pace(fast.avgSpeed!)) /\(fmt.distLabel) average, \(Int(fast.hardShare * 100))% hard sessions).")
        }
        if let eff = used.filter({ $0.efficiency != nil && $0.runs >= 4 }).max(by: { ($0.efficiency ?? 0) < ($1.efficiency ?? 0) }),
           let e = eff.efficiency, e > 1.02, used.count > 1 {
            out.append("You run \(Int(((e - 1) * 100).rounded()))% more efficiently (speed per heartbeat) in \(eff.gear.name).")
        }
        for s in stats where s.wear >= 0.85 {
            out.append("\(s.gear.name) is at \(Int(s.wear * 100))% of its lifespan — time to break in a replacement alongside it.")
        }
        if let long = used.max(by: { $0.longShare < $1.longShare }), long.longShare > 0.4, used.count > 1 {
            out.append("\(long.gear.name) is your long-run shoe (\(Int(long.longShare * 100))% of its runs).")
        }
        return out
    }
}

struct ShoeRotationSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let stats = Coach.shoeStats(model)
        if stats.contains(where: { $0.runs > 0 }) {
            Section {
                ForEach(stats.filter { $0.runs > 0 }) { s in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(s.gear.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int((s.share * 100).rounded()))% of running").font(.caption).foregroundStyle(.secondary)
                        }
                        GeometryReader { g in
                            Capsule().fill(Color.brand.gradient).frame(width: max(4, g.size.width * s.share))
                        }
                        .frame(height: 6)
                        HStack(spacing: 16) {
                            Text("\(s.runs) runs")
                            if let v = s.avgSpeed { Text("\(fmt.pace(v)) /\(fmt.distLabel)") }
                            if let hr = s.avgHR { Text("\(Int(hr)) bpm") }
                            Text("\(Int(s.hardShare * 100))% hard")
                        }
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }
                ForEach(Coach.shoeInsights(stats, fmt: fmt), id: \.self) { line in
                    Label(line, systemImage: "lightbulb.fill").font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Rotation · Last 6 Months")
            }
        }
    }
}
