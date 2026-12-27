import SwiftUI

struct TrainingLogPreview: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -27, to: cal.startOfDay(for: Date()))!
        var byDay: [Date: Double] = [:]
        var color: [Date: Color] = [:]
        for a in model.activities where a.start >= start {
            let d = cal.startOfDay(for: a.start)
            byDay[d, default: 0] += a.movingTime
            color[d] = a.sport.color
        }
        let maxT = max(byDay.values.max() ?? 1, 1800)
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Training Log", subtitle: "Last 4 weeks") {
                Image(systemName: "chevron.right").accessibilityHidden(true).foregroundStyle(.tertiary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                ForEach(0..<28, id: \.self) { i in
                    let d = cal.date(byAdding: .day, value: i, to: start)!
                    let t = byDay[d] ?? 0
                    ZStack {
                        Circle().fill(Color(.tertiarySystemFill)).frame(width: 6, height: 6)
                        if t > 0 {
                            Circle().fill((color[d] ?? .brand).gradient)
                                .frame(width: 10 + 26 * sqrt(t / maxT), height: 10 + 26 * sqrt(t / maxT))
                        }
                    }
                    .frame(height: 38)
                }
            }
        }
        .card()
        .accessibilityLabel("Training log, last four weeks")
    }
}

struct TrainingLogView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var selectedDay: Date?

    var body: some View {
        let cal = Calendar.current
        let monthEnd = cal.date(byAdding: .month, value: 1, to: month)!
        let inMonth = model.activities.filter { $0.start >= month && $0.start < monthEnd }
        let byDay = Dictionary(grouping: inMonth) { cal.startOfDay(for: $0.start) }
        let maxT = max(byDay.values.map { $0.reduce(0) { $0 + $1.movingTime } }.max() ?? 1, 1800)
        let totals = model.totals(sport: nil, from: month, to: monthEnd)
        let firstWeekday = cal.component(.weekday, from: month)
        let offset = (firstWeekday - cal.firstWeekday + 7) % 7
        let dayCount = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let symbols = cal.veryShortWeekdaySymbols
        let orderedSymbols = Array(symbols[(cal.firstWeekday - 1)...] + symbols[..<(cal.firstWeekday - 1)])

        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 16) {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).floatingControlBackground() }
                            .accessibilityLabel("Previous month")
                        Spacer()
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right").accessibilityHidden(true).frame(width: 44, height: 44).floatingControlBackground() }
                            .disabled(monthEnd > Date())
                            .accessibilityLabel("Next month")
                    }
                    HeroNumber(value: fmt.distance(totals.distance, decimals: 0), unit: fmt.distLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatRow {
                        StatTile(label: "Activities", value: "\(totals.count)")
                        StatTile(label: "Time", value: fmt.hours(totals.time))
                        StatTile(label: "Elev", value: fmt.elevation(totals.elevation), unit: fmt.elevLabel)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                        // Grid children need IDs that are unique across all three loops, or days go missing.
                        ForEach(orderedSymbols.indices.map { (id: "weekday-\($0)", name: orderedSymbols[$0]) }, id: \.id) { item in
                            Text(item.name).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        ForEach((0..<offset).map { "blank-\($0)" }, id: \.self) { _ in Color.clear.frame(height: 44) }
                        ForEach((1...dayCount).map { (id: "day-\($0)", n: $0) }, id: \.id) { item in
                            let n = item.n
                            let d = cal.date(byAdding: .day, value: n - 1, to: month)!
                            let acts = byDay[d] ?? []
                            let t = acts.reduce(0) { $0 + $1.movingTime }
                            Button {
                                selectedDay = acts.isEmpty ? nil : d
                            } label: {
                                ZStack {
                                    if t > 0 {
                                        Circle()
                                            .fill((acts.max { $0.movingTime < $1.movingTime }?.sport.color ?? .brand).gradient)
                                            .frame(width: 14 + 26 * sqrt(t / maxT), height: 14 + 26 * sqrt(t / maxT))
                                    }
                                    Text("\(n)")
                                        .font(.caption2.weight(cal.isDateInToday(d) ? .heavy : .regular))
                                        .foregroundStyle(t > 0 ? Color.white : Color.secondary)
                                }
                                .frame(height: 44)
                                .frame(maxWidth: .infinity)
                                .overlay {
                                    if selectedDay == d {
                                        Circle().stroke(Color.primary, lineWidth: 1.5).frame(width: 42, height: 42)
                                    }
                                }
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel("\(d.formatted(date: .abbreviated, time: .omitted)), \(acts.count) activities")
                        }
                    }
                }
                .card()

                let shown = selectedDay.flatMap { byDay[$0] } ?? inMonth
                VStack(alignment: .leading, spacing: 12) {
                    Text(selectedDay.map { $0.formatted(date: .complete, time: .omitted) } ?? "All activities this month")
                        .font(.headline)
                    if shown.isEmpty {
                        Text("No activities").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(shown) { a in
                        NavigationLink(value: a) { CompactActivityRow(activity: a) }
                            .buttonStyle(.pressable)
                        if a.id != shown.last?.id { Divider() }
                    }
                }
                .card()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.pageBackground)
        .navigationTitle("Training Log")
        .navigationBarTitleDisplayMode(.inline)
        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
            if v.translation.width > 60 { shift(-1) } else if v.translation.width < -60, monthEnd <= Date() { shift(1) }
        })
    }

    private func shift(_ n: Int) {
        withAnimation(.snappy) {
            month = Calendar.current.date(byAdding: .month, value: n, to: month)!
            selectedDay = nil
        }
    }
}

struct CompactActivityRow: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let a = activity
        HStack(spacing: 12) {
            SportBadge(sport: a.sport, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title(for: a)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(a.start.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(a.hasDistance ? fmt.distanceWithUnit(a.distance) : fmt.durationShort(a.movingTime))
                    .font(.subheadline.monospacedDigit())
                if a.hasDistance {
                    let ps = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
                    Text(ps.0 + ps.1).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}
