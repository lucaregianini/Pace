import SwiftUI
import Charts

struct YouView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let all = model.totals(sport: nil, from: .distantPast, to: .distantFuture)
        let cal = Calendar.current
        let yearStart = cal.dateInterval(of: .year, for: Date())!.start
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            Group {
                                if let initial = model.user.athleteName.trimmingCharacters(in: .whitespaces).first {
                                    Text(String(initial).uppercased()).font(.title.weight(.bold))
                                } else {
                                    Image(systemName: "person.fill").font(.title)
                                }
                            }
                            .foregroundStyle(Color.onBrand)
                            .frame(width: 64, height: 64)
                            .background(Color.brand.gradient, in: Circle())
                            .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.user.athleteName).font(.title2.weight(.bold))
                                if let first = model.activities.last {
                                    Text("Training since \(first.start.formatted(.dateTime.month(.wide).year()))")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        StatRow {
                            StatTile(label: "Activities", value: "\(all.count)")
                            StatTile(label: "Distance", value: fmt.distance(all.distance, decimals: 0), unit: fmt.distLabel)
                            StatTile(label: "Time", value: fmt.hours(all.time))
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section("\(String(cal.component(.year, from: Date()))) by Sport") {
                    ForEach(model.availableSports) { s in
                        let t = model.totals(sport: s, from: yearStart, to: .distantFuture)
                        if t.count > 0 {
                            HStack(spacing: 12) {
                                SportBadge(sport: s, size: 30)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(s.plural).font(.subheadline.weight(.semibold))
                                    Text("\(t.count) · \(fmt.hours(t.time))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if s.tracksDistance {
                                    Text(fmt.distanceWithUnit(t.distance, decimals: 0)).font(.subheadline.monospacedDigit())
                                }
                            }
                        }
                    }
                }

                Section {
                    NavigationLink { YearInSportView() } label: { Label("Year in Sport", systemImage: "sparkles") }
                    NavigationLink { TrainingLogView() } label: { Label("Training Log", systemImage: "calendar") }
                    NavigationLink { SegmentsListView() } label: { Label("Segments", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                    NavigationLink { GoalsView() } label: { Label("Goals", systemImage: "target") }
                    NavigationLink { GearListView() } label: { Label("Gear", systemImage: "shoeprints.fill") }
                }

            }
            .navigationTitle("You")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView() } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .activityDestinations()
        }
    }
}

struct YearInSportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var year = Calendar.current.component(.year, from: Date())

    var body: some View {
        let cal = Calendar.current
        let years = Array(Set(model.activities.map { cal.component(.year, from: $0.start) })).sorted(by: >)
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
        let end = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1))!
        let acts = model.activities.filter { $0.start >= start && $0.start < end }
        let totals = model.totals(sport: nil, from: start, to: end)
        let activeDays = Set(acts.map { cal.startOfDay(for: $0.start) }).count
        let byMonth: [(Int, Double)] = (1...12).map { m in
            (m, acts.filter { cal.component(.month, from: $0.start) == m }.reduce(0) { $0 + $1.movingTime } / 3600)
        }
        let byWeekday: [(Int, Int)] = (1...7).map { d in (d, acts.filter { cal.component(.weekday, from: $0.start) == d }.count) }
        let byHour: [(String, Int)] = [("Morning", 4..<11), ("Midday", 11..<14), ("Afternoon", 14..<18), ("Evening", 18..<22)].map { name, r in
            (name, acts.filter { r.contains(cal.component(.hour, from: $0.start)) }.count)
        }
        let topMonth = byMonth.max { $0.1 < $1.1 }
        let prs = acts.reduce(0) { n, a in
            n + (model.analyses[a.id]?.bestEfforts.keys.filter { model.insights.bestEfforts[$0]?.first?.activityID == a.id }.count ?? 0)
        }

        ScrollView {
            VStack(spacing: 16) {
                Picker("Year", selection: $year) {
                    ForEach(years.isEmpty ? [year] : years, id: \.self) { Text(String($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .trailing)

                VStack(alignment: .leading, spacing: 18) {
                    Text("Your \(String(year))")
                        .scaledFont(34, weight: .bold, design: .rounded)
                    StatRow {
                        StatTile(label: "Activities", value: "\(totals.count)", large: true)
                        StatTile(label: "Active Days", value: "\(activeDays)", large: true)
                    }
                    StatRow {
                        StatTile(label: "Distance", value: fmt.distance(totals.distance, decimals: 0), unit: fmt.distLabel, large: true)
                        StatTile(label: "Time", value: fmt.hours(totals.time), large: true)
                    }
                    StatRow {
                        StatTile(label: "Elevation", value: fmt.elevation(totals.elevation), unit: fmt.elevLabel, large: true)
                        StatTile(label: "Calories", value: "\(Int(totals.energy / 1000))k", unit: "kcal", large: true)
                    }
                    if prs > 0 {
                        Label("\(prs) all-time best efforts set this year", systemImage: "trophy.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                    }
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    CardHeader("Every Day of \(String(year))", subtitle: "\(activeDays) active days")
                    YearGrid(year: year, minutesByDay: Dictionary(grouping: acts) { cal.startOfDay(for: $0.start) }
                        .mapValues { $0.reduce(0) { $0 + $1.movingTime } / 60 })
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    CardHeader("Hours per Month", subtitle: topMonth.map { "Biggest month: \(cal.monthSymbols[$0.0 - 1])" })
                    Chart(byMonth, id: \.0) { m in
                        BarMark(x: .value("Month", cal.shortMonthSymbols[m.0 - 1]), y: .value("Hours", m.1))
                            .foregroundStyle(m.0 == topMonth?.0 ? Color.brand : Color.brand.opacity(0.45))
                            .cornerRadius(4)
                    }
                    .frame(height: 170)
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    CardHeader("Favorite Days", subtitle: "Activities by day of week")
                    Chart(byWeekday, id: \.0) { d in
                        BarMark(x: .value("Day", cal.shortWeekdaySymbols[d.0 - 1]), y: .value("Count", d.1))
                            .foregroundStyle(Color.blue.gradient)
                            .cornerRadius(4)
                    }
                    .frame(height: 140)
                    CardHeader("Time of Day")
                    StatRow {
                        ForEach(byHour, id: \.0) { h in StatTile(label: h.0, value: "\(h.1)") }
                    }
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    CardHeader("Sport Mix")
                    let mix = Dictionary(grouping: acts, by: \.sport).map { ($0.key, $0.value.reduce(0) { $0 + $1.movingTime }) }
                        .sorted { $0.1 > $1.1 }
                    Chart(mix, id: \.0) { m in
                        SectorMark(angle: .value("Time", m.1), innerRadius: .ratio(0.6), angularInset: 1.5)
                            .foregroundStyle(m.0.color)
                            .cornerRadius(3)
                    }
                    .frame(height: 180)
                    ForEach(mix, id: \.0) { m in
                        HStack {
                            Circle().fill(m.0.color).frame(width: 10, height: 10)
                            Text(m.0.plural).font(.subheadline)
                            Spacer()
                            Text(fmt.hours(m.1)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
                .card()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.pageBackground)
        .navigationTitle("Year in Sport")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// GitHub-style grid of every day in the year, shaded by training minutes.
struct YearGrid: View {
    let year: Int
    let minutesByDay: [Date: Double]

    var body: some View {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
        let offset = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .year, for: start)?.count ?? 365
        let maxM = max(minutesByDay.values.max() ?? 60, 60)
        Canvas { ctx, size in
            let cols = CGFloat((days + offset + 6) / 7)
            let cell = min(size.width / cols, size.height / 7)
            let gap = cell * 0.18
            for i in 0..<days {
                let idx = i + offset
                let col = CGFloat(idx / 7), row = CGFloat(idx % 7)
                let rect = CGRect(x: col * cell, y: row * cell, width: cell - gap, height: cell - gap)
                let d = cal.date(byAdding: .day, value: i, to: start)!
                let m = minutesByDay[d] ?? 0
                let color: Color = m > 0 ? Color.brand.opacity(0.25 + 0.75 * min(1, sqrt(m / maxM))) : Color(.tertiarySystemFill)
                ctx.fill(Path(roundedRect: rect, cornerRadius: cell * 0.2), with: .color(color))
            }
        }
        .frame(height: 64)
        .accessibilityLabel("Calendar of training days in \(String(year))")
    }
}
