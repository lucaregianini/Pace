import SwiftUI
import Charts

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Sport?
    @State private var search = ""
    /// False while a workout or another page is open on this tab.
    @Binding var isAtRoot: Bool
    @State private var path = NavigationPath()
    @Namespace private var zoom

    private var filtered: [ActivitySummary] {
        model.activities.filter { a in
            (filter == nil || a.sport == filter)
                && (search.isEmpty || model.title(for: a).localizedCaseInsensitiveContains(search)
                    || (model.annotation(for: a.id).notes ?? "").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: 16) {
                    AnalysisStatusView()
                    WeekSnapshotCard()
                    if !TodayPlacement.usesAccessory { TodayRunButton() }
                    if filtered.isEmpty {
                        if model.phase == .loading {
                            ForEach(0..<3, id: \.self) { _ in SkeletonCard() }
                            Text("Importing workouts…").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            if search.isEmpty {
                                ContentUnavailableView("No Activities Yet", systemImage: "figure.run.circle",
                                                       description: Text("Record a workout with Apple Watch or the Fitness app and it appears here automatically. If you already have workouts, check Pace's access in Settings › Health › Data Access & Devices."))
                                    .padding(.vertical, 24)
                            } else {
                                ContentUnavailableView.search(text: search)
                            }
                        }
                    }
                    ForEach(filtered) { a in
                        NavigationLink(value: a) {
                            ActivityCard(activity: a)
                        }
                        .buttonStyle(.pressable)
                        .matchedTransitionSource(id: a.id, in: zoom)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Opens activity details")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle("Activities")
            .searchable(text: $search, prompt: "Search titles and notes")
            .toolbar {
                if model.availableSports.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Sport", selection: $filter.animation(.snappy)) {
                                Label("All Sports", systemImage: "square.grid.2x2").tag(Sport?.none)
                                ForEach(model.availableSports) { s in
                                    Label(s.plural, systemImage: s.symbol).tag(Optional(s))
                                }
                            }
                        } label: {
                            Label(filter.map { "Showing \($0.plural)" } ?? "Filter by Sport", systemImage: filter?.symbol ?? "line.3.horizontal.decrease")
                        }
                    }
                }
            }
            .refreshable { await model.refresh(force: true) }
            .activityDestinations(zoom: zoom)
            .sensoryFeedback(.selection, trigger: filter)
            .onChange(of: path.isEmpty, initial: true) { _, empty in isAtRoot = empty }
            .onChange(of: model.pendingActivityID, initial: true) { _, id in
                guard let id, let a = model.activity(id) else { return }
                path = NavigationPath()
                path.append(a)
                model.pendingActivityID = nil
            }
            .onChange(of: model.activities.count) { _, _ in
                // A deep link may arrive before workouts have loaded.
                if let id = model.pendingActivityID, let a = model.activity(id) {
                    path.append(a)
                    model.pendingActivityID = nil
                }
            }
        }
    }
}

struct WeekSnapshotCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dts
    @Environment(\.fmt) private var fmt

    var body: some View {
        let cal = Calendar.current
        let week = cal.dateInterval(of: .weekOfYear, for: Date())!
        let lastWeekStart = cal.date(byAdding: .day, value: -7, to: week.start)!
        let sport = model.primarySport
        let now = model.totals(sport: nil, from: week.start, to: week.end)
        let last = model.totals(sport: nil, from: lastWeekStart, to: week.start)
        let days: [(Date, Double)] = (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: week.start)!
            let t = model.totals(sport: nil, from: d, to: cal.date(byAdding: .day, value: 1, to: d)!)
            return (d, t.time / 60)
        }
        let goal = model.user.goals.first { $0.period == .week }

        let layout = dts.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 16))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text("This Week").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                HeroNumber(value: fmt.distance(now.distance, decimals: 1), unit: fmt.distLabel)
                Text(summary(now, last: last.time, goal: goal))
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Chart(days, id: \.0) { day in
                BarMark(x: .value("Day", day.0, unit: .day), y: .value("Minutes", max(day.1, 1.5)), width: .ratio(0.55))
                    .foregroundStyle(day.1 == 0 ? Color(.tertiarySystemFill) : cal.isDateInToday(day.0) ? Color.brand : Color.brand.opacity(0.45))
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...max(30, days.map(\.1).max() ?? 30))
            .frame(maxWidth: dts.isAccessibilitySize ? .infinity : 152)
            .frame(height: 80)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Minutes of training per day this week")
            .accessibilityValue(days.map { "\($0.0.formatted(.dateTime.weekday(.wide))) \(Int($0.1)) minutes" }.joined(separator: ", "))
        }
        .card()
        .accessibilityElement(children: .contain)
        .id(sport)
    }

    private func summary(_ now: Totals, last: Double, goal: Goal?) -> String {
        guard now.count > 0 else { return "No workouts yet this week" }
        var parts = ["\(fmt.durationShort(now.time)) · \(now.count) workout\(now.count == 1 ? "" : "s")"]
        if let goal {
            parts.append("\(Int((model.progress(for: goal) / max(goal.target, 1) * 100).rounded()))% of goal")
        } else if last > 0 {
            let pct = Int(((now.time - last) / last * 100).rounded())
            parts.append("\(abs(pct))% \(pct >= 0 ? "more" : "less") than last week")
        }
        return parts.joined(separator: "\n")
    }
}

struct GoalRing: View {
    let progress: Double
    var size: CGFloat = 56
    var lineWidth: CGFloat = 7
    var color: Color = .brand

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0.001, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((progress * 100).rounded()))%")
                .font(.caption2.weight(.bold)).fontDesign(.rounded)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(lineWidth)
                .monospacedDigit()
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal \(Int(progress * 100)) percent complete")
    }
}
