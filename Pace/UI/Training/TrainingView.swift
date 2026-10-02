import SwiftUI
import Charts

struct TrainingView: View {
    @Environment(AppModel.self) private var model
    @State private var showingReview = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    AnalysisStatusView()
                    PlanSummaryCard()
                    WeekInReviewCard()
                    TrainingStatusCard()
                    WeeklyEffortCard()
                    FitnessCard()
                    WeeklyVolumeCard()
                    YearProgressCard()
                    NavigationLink(value: Route.trainingLog) { TrainingLogPreview() }
                        .buttonStyle(.pressable)
                    StreaksCard()
                    GoalsSummaryCard()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle("Training")
            .activityDestinations()
            .sheet(isPresented: $showingReview) {
                NavigationStack {
                    WeeklyReviewView(date: Date())
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showingReview = false } } }
                        .activityDestinations()
                }
            }
            // Requests from the weekly notification or a link arrive while the tab is switching (or an alert is
            // dismissing), when a sheet can't present yet — hand them over after a beat.
            .task(id: model.showWeeklyReview) {
                guard model.showWeeklyReview else { return }
                try? await Task.sleep(for: .milliseconds(600))
                model.showWeeklyReview = false
                showingReview = true
            }
        }
    }
}

struct TrainingStatusCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = model.insights.fitness.last
        let status = TrainingStatus(point: today)
        let weekAgo = model.insights.fitness.dropLast(7).last
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: status.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(status.color.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Training Status").font(.caption).foregroundStyle(.secondary)
                    Text(status.title).font(.title2.weight(.bold))
                }
            }
            Text(status.message).font(.subheadline).foregroundStyle(.secondary)
            if let today {
                StatRow {
                    StatTile(label: "Fitness", value: "\(Int(today.fitness.rounded()))",
                             unit: weekAgo.map { trend(today.fitness - $0.fitness) })
                    StatTile(label: "Fatigue", value: "\(Int(today.fatigue.rounded()))")
                    StatTile(label: "Form", value: "\(Int(today.form.rounded()))")
                }
            }
        }
        .card()
    }

    private func trend(_ d: Double) -> String {
        d >= 0 ? "▲\(Int(d.rounded()))" : "▼\(Int(-d.rounded()))"
    }
}

struct FitnessCard: View {
    @Environment(AppModel.self) private var model
    @State private var days = 90
    @State private var selected: Date?

    var body: some View {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let pts = model.insights.fitness.filter { $0.date >= cutoff }
        let sel = selected.flatMap { d in pts.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }

        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Fitness & Freshness", subtitle: "Long-term load vs. short-term fatigue")
            Picker("Range", selection: $days) {
                Text("1M").tag(30); Text("3M").tag(90); Text("6M").tag(180); Text("1Y").tag(365)
            }
            .pickerStyle(.segmented)

            if pts.count < 2 {
                Text("Fitness appears once you have workouts with heart rate.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 30)
            } else {
                HStack {
                    if let sel {
                        StatTile(label: sel.date.formatted(.dateTime.month().day()), value: "\(Int(sel.fitness.rounded()))", unit: "fitness")
                        StatTile(label: "Fatigue", value: "\(Int(sel.fatigue.rounded()))")
                        StatTile(label: "Form", value: "\(Int(sel.form.rounded()))")
                    } else {
                        legend("Fitness", .brand)
                        legend("Fatigue", .purple)
                        legend("Form", .indigo)
                        Spacer()
                    }
                }
                .frame(minHeight: 44)
                Chart {
                    ForEach(pts) { p in
                        LineMark(x: .value("Date", p.date), y: .value("Value", p.fitness), series: .value("Series", "Fitness"))
                            .foregroundStyle(Color.brand)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                        LineMark(x: .value("Date", p.date), y: .value("Value", p.fatigue), series: .value("Series", "Fatigue"))
                            .foregroundStyle(Color.purple.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1.5))
                    }
                    if let sel {
                        RuleMark(x: .value("Date", sel.date)).foregroundStyle(Color.primary.opacity(0.3))
                    }
                }
                .chartXSelection(value: $selected)
                .frame(height: 170)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Fitness and fatigue chart")
                .accessibilityValue(pts.last.map { "Today: fitness \(Int($0.fitness)), fatigue \(Int($0.fatigue)), form \(Int($0.form))" } ?? "")

                Chart(pts) { p in
                    BarMark(x: .value("Date", p.date, unit: .day), y: .value("Form", p.form))
                        .foregroundStyle(p.form >= 0 ? Color.indigo : Color.indigo.opacity(0.45))
                }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .chartXAxis(.hidden)
                .frame(height: 60)
                Text("Fitness is your 42-day training load; Fatigue is the last 7 days. Form = Fitness − Fatigue: negative means you're building, positive means you're fresh.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct WeeklyVolumeCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var metric: GoalMetric = .distance
    @State private var sport: Sport?
    @State private var weeks = 12

    var body: some View {
        let cal = Calendar.current
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let data: [(Date, Double)] = (0..<weeks).reversed().map { i in
            let s = cal.date(byAdding: .weekOfYear, value: -i, to: thisWeek)!
            let e = cal.date(byAdding: .weekOfYear, value: 1, to: s)!
            return (s, display(model.totals(sport: sport, from: s, to: e).value(metric)))
        }
        let avg = data.dropLast().map(\.1).reduce(0, +) / Double(max(1, data.count - 1))

        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Weekly Volume", subtitle: "Avg \(formatted(avg)) per week") {
                Menu {
                    Picker("Sport", selection: $sport) {
                        Text("All Sports").tag(Sport?.none)
                        ForEach(model.availableSports) { Text($0.plural).tag(Optional($0)) }
                    }
                    Picker("Weeks", selection: $weeks) {
                        Text("12 weeks").tag(12); Text("26 weeks").tag(26); Text("52 weeks").tag(52)
                    }
                } label: {
                    Label(sport?.plural ?? "All", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.subheadline.weight(.semibold))
                }
            }
            Picker("Metric", selection: $metric) {
                ForEach(GoalMetric.allCases) { Text($0 == .count ? "Count" : $0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            Chart {
                ForEach(data, id: \.0) { w in
                    BarMark(x: .value("Week", w.0, unit: .weekOfYear), y: .value("Value", w.1))
                        .foregroundStyle(w.0 == thisWeek ? Color.brand : Color.brand.opacity(0.4))
                        .cornerRadius(4)
                }
                RuleMark(y: .value("Average", avg))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: weeks > 26 ? 8 : weeks > 12 ? 4 : 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .frame(height: 180)
        }
        .card()
    }

    private func display(_ v: Double) -> Double {
        switch metric {
        case .distance: v / fmt.distUnit
        case .time: v / 3600
        case .elevation: fmt.elevationValue(v)
        case .count: v
        }
    }

    private func formatted(_ v: Double) -> String {
        switch metric {
        case .distance: String(format: "%.1f %@", v, fmt.distLabel)
        case .time: String(format: "%.1f h", v)
        case .elevation: "\(Int(v)) \(fmt.elevLabel)"
        case .count: String(format: "%.1f", v)
        }
    }
}

struct YearProgressCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var sport: Sport?

    struct P: Identifiable { let date: Date; let value: Double; let series: String; var id: String { "\(series)-\(date.timeIntervalSince1970)" } }

    var body: some View {
        let cal = Calendar.current
        let year = cal.component(.year, from: Date())
        let pts = series(year: year, shift: 0) + series(year: year - 1, shift: 1)
        let current = pts.filter { $0.series == "\(year)" }.last?.value ?? 0
        let lastYearSameDay = pts.filter { $0.series == "\(year - 1)" && $0.date <= Date() }.last?.value ?? 0

        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Year to Date", subtitle: "Cumulative distance vs. last year") {
                Menu {
                    Picker("Sport", selection: $sport) {
                        Text("All Sports").tag(Sport?.none)
                        ForEach(model.availableSports.filter(\.tracksDistance)) { Text($0.plural).tag(Optional($0)) }
                    }
                } label: {
                    Label(sport?.plural ?? "All", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.subheadline.weight(.semibold))
                }
            }
            StatRow {
                StatTile(label: "\(year)", value: String(format: "%.0f", current), unit: fmt.distLabel)
                StatTile(label: "\(year - 1) by today", value: String(format: "%.0f", lastYearSameDay), unit: fmt.distLabel)
                StatTile(label: "Difference", value: (current >= lastYearSameDay ? "+" : "") + String(format: "%.0f", current - lastYearSameDay), unit: fmt.distLabel)
            }
            Chart(pts) { p in
                LineMark(x: .value("Date", p.date), y: .value("Distance", p.value), series: .value("Year", p.series))
                    .foregroundStyle(p.series == "\(year)" ? Color.brand : Color.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: p.series == "\(year)" ? 2.5 : 1.5))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .frame(height: 170)
        }
        .card()
    }

    private func series(year: Int, shift: Int) -> [P] {
        let cal = Calendar.current
        guard let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return [] }
        var daily: [Date: Double] = [:]
        for a in model.activities where a.start >= start && a.start < end && (sport == nil || a.sport == sport) && a.hasDistance {
            daily[cal.startOfDay(for: a.start), default: 0] += a.distance
        }
        var out: [P] = []
        var cum = 0.0
        var day = start
        let limit = min(end, shift == 0 ? Date() : end)
        while day < limit {
            cum += daily[day] ?? 0
            if cal.component(.day, from: day) % 3 == 1 || daily[day] != nil {
                let plotted = cal.date(byAdding: .year, value: shift, to: day) ?? day
                out.append(P(date: plotted, value: cum / fmt.distUnit, series: "\(year)"))
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return out
    }
}

struct StreaksCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let cal = Calendar.current
        let days = Set(model.activities.map { cal.startOfDay(for: $0.start) })
        let weeks = Set(model.activities.compactMap { cal.dateInterval(of: .weekOfYear, for: $0.start)?.start })
        let yearStart = cal.dateInterval(of: .year, for: Date())!.start

        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Streaks")
            StatRow {
                StatTile(label: "Week streak", value: "\(weekStreak(weeks))", unit: "wks")
                StatTile(label: "Day streak", value: "\(dayStreak(days))", unit: "days")
                StatTile(label: "Active days \(cal.component(.year, from: Date()))", value: "\(days.filter { $0 >= yearStart }.count)")
            }
            Text("Longest day streak ever: \(longestStreak(days)) days")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func weekStreak(_ weeks: Set<Date>) -> Int {
        let cal = Calendar.current
        var w = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        if !weeks.contains(w) { w = cal.date(byAdding: .weekOfYear, value: -1, to: w)! }
        var n = 0
        while weeks.contains(w) { n += 1; w = cal.date(byAdding: .weekOfYear, value: -1, to: w)! }
        return n
    }

    private func dayStreak(_ days: Set<Date>) -> Int {
        let cal = Calendar.current
        var d = cal.startOfDay(for: Date())
        if !days.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while days.contains(d) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    private func longestStreak(_ days: Set<Date>) -> Int {
        let cal = Calendar.current
        var best = 0
        for d in days {
            guard let prev = cal.date(byAdding: .day, value: -1, to: d), !days.contains(prev) else { continue }
            var n = 1, cur = d
            while let next = cal.date(byAdding: .day, value: 1, to: cur), days.contains(next) { n += 1; cur = next }
            best = max(best, n)
        }
        return best
    }
}

struct GoalsSummaryCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Goals") {
                NavigationLink("Manage", value: Route.goals)
                    .font(.subheadline.weight(.semibold))
            }
            if model.user.goals.isEmpty {
                Text("Set weekly, monthly or yearly targets for distance, time, elevation or number of workouts.")
                    .font(.subheadline).foregroundStyle(.secondary)
                NavigationLink(value: Route.goals) {
                    Label("Set a Goal", systemImage: "target")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            } else {
                ForEach(model.user.goals) { g in GoalRow(goal: g) }
            }
        }
        .card()
    }
}

struct GoalRow: View {
    let goal: Goal
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let value = model.progress(for: goal)
        let p = value / max(goal.target, 1)
        HStack(spacing: 14) {
            GoalRing(progress: p, size: 50, lineWidth: 6, color: goal.sport?.color ?? .brand)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(goal.period.name) \(goal.sport?.name ?? "All Sports") \(goal.metric.name)")
                    .font(.subheadline.weight(.semibold))
                Text("\(fmt.goalValue(value, metric: goal.metric)) of \(fmt.goalValue(goal.target, metric: goal.metric))")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                Text(paceNote(value: value))
                    .font(.caption).foregroundStyle(p >= 1 ? .green : .secondary)
            }
            Spacer()
        }
    }

    private func paceNote(value: Double) -> String {
        guard let interval = Calendar.current.dateInterval(of: goal.period.component, for: Date()) else { return "" }
        if value >= goal.target { return "Goal complete" }
        let elapsed = Date().timeIntervalSince(interval.start) / interval.duration
        let expected = goal.target * elapsed
        return value >= expected ? "Ahead of pace" : "\(fmt.goalValue(expected - value, metric: goal.metric)) behind pace"
    }
}

struct WeeklyEffortCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let cal = Calendar.current
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let weeks: [(Date, Double)] = (0..<8).reversed().map { i in
            let s = cal.date(byAdding: .weekOfYear, value: -i, to: thisWeek)!
            let e = cal.date(byAdding: .weekOfYear, value: 1, to: s)!
            let sum = model.activities.filter { $0.start >= s && $0.start < e }.reduce(0) { $0 + (model.insights.effort[$1.id] ?? 0) }
            return (s, sum)
        }
        let previous = weeks.dropLast().suffix(3).map(\.1)
        let lo = (previous.min() ?? 0) * 0.85, hi = (previous.max() ?? 0) * 1.1
        let current = weeks.last?.1 ?? 0
        let status: (String, Color) = current > hi ? ("Above your range", .red) : current >= lo ? ("Within your range", .green) : ("Below your range", .blue)

        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Weekly Relative Effort", subtitle: "Compared with your previous 3 weeks")
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(current.rounded()))")
                    .scaledFont(40, weight: .bold, design: .rounded)
                    .foregroundStyle(EffortLevel.color(current / 4))
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.0).font(.subheadline.weight(.semibold)).foregroundStyle(status.1)
                    Text("Range \(Int(lo))–\(Int(hi))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
            }
            Chart {
                RectangleMark(xStart: .value("Start", weeks.first!.0), xEnd: .value("End", cal.date(byAdding: .weekOfYear, value: 1, to: thisWeek)!),
                              yStart: .value("Low", lo), yEnd: .value("High", hi))
                    .foregroundStyle(Color.green.opacity(0.12))
                ForEach(weeks, id: \.0) { w in
                    BarMark(x: .value("Week", w.0, unit: .weekOfYear), y: .value("Effort", w.1), width: .ratio(0.55))
                        .foregroundStyle(w.0 == thisWeek ? Color.brand : Color.brand.opacity(0.4))
                        .cornerRadius(4)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .frame(height: 140)
        }
        .card()
    }
}
