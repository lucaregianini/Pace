import SwiftUI
import Charts

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Sport?
    @State private var search = ""

    private var filtered: [ActivitySummary] {
        model.activities.filter { a in
            (filter == nil || a.sport == filter)
                && (search.isEmpty || model.title(for: a).localizedCaseInsensitiveContains(search)
                    || (model.annotation(for: a.id).notes ?? "").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    AnalysisStatusView()
                    WeekSnapshotCard()
                    if model.availableSports.count > 1 {
                        SportFilterBar(selection: $filter, sports: model.availableSports)
                    }
                    if filtered.isEmpty {
                        if model.phase == .loading {
                            ProgressView("Importing workouts…").padding(.vertical, 60)
                        } else {
                            EmptyStateView(
                                symbol: "figure.run.circle",
                                title: search.isEmpty ? "No Activities Yet" : "No Matches",
                                message: search.isEmpty
                                    ? "Record a workout with Apple Watch or the Fitness app and it will appear here automatically. If you have workouts already, check Pace's access in Settings › Health › Data Access & Devices."
                                    : "Try a different search."
                            )
                        }
                    }
                    ForEach(filtered) { a in
                        NavigationLink(value: a) {
                            ActivityCard(activity: a)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.pageBackground)
            .navigationTitle("Activities")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search titles and notes")
            .refreshable { await model.refresh(force: true) }
            .activityDestinations()
        }
    }
}

struct WeekSnapshotCard: View {
    @Environment(AppModel.self) private var model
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

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This Week").font(.headline)
                    Text(deltaText(now: now.time, last: last.time))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if let goal {
                    GoalRing(progress: model.progress(for: goal) / max(goal.target, 1), size: 44, lineWidth: 6)
                }
            }
            HStack(spacing: 8) {
                StatTile(label: "Distance", value: fmt.distance(now.distance, decimals: 1), unit: fmt.distLabel)
                StatTile(label: "Time", value: fmt.durationShort(now.time))
                StatTile(label: "Elevation", value: fmt.elevation(now.elevation), unit: fmt.elevLabel)
                StatTile(label: "Workouts", value: "\(now.count)")
            }
            Chart(days, id: \.0) { day in
                BarMark(x: .value("Day", day.0, unit: .day), y: .value("Minutes", day.1), width: .ratio(0.45))
                    .foregroundStyle(cal.isDateInToday(day.0) ? Color.brand : Color.brand.opacity(0.45))
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 70)
            .accessibilityLabel("Minutes of training per day this week")
        }
        .card()
        .accessibilityElement(children: .contain)
        .id(sport)
    }

    private func deltaText(now: Double, last: Double) -> String {
        guard last > 0 else { return now > 0 ? "Off to a strong start" : "No workouts yet this week" }
        let pct = Int(((now - last) / last * 100).rounded())
        return pct >= 0 ? "\(pct)% more time than last week" : "\(-pct)% less time than last week"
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
                .font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Goal \(Int(progress * 100)) percent complete")
    }
}
