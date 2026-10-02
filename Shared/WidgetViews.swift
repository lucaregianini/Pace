import WidgetKit
import SwiftUI

private let brand = Color.brand

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}


// MARK: Shared pieces

struct EmptyWidgetView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "figure.run.circle.fill")
                .font(.title)
                .foregroundStyle(brand).widgetAccentable()
            Text("Open Pace to sync your training")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }
}

struct DayBars: View {
    let minutes: [Double]
    let letters: [String]
    let today: Int
    var showLetters = true

    var body: some View {
        let maxM = max(minutes.max() ?? 0, 30)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(minutes.indices, id: \.self) { i in
                VStack(spacing: 3) {
                    GeometryReader { g in
                        VStack {
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(i == today ? brand : brand.opacity(minutes[i] > 0 ? 0.45 : 0.15))
                                .widgetAccentable(i == today)
                                .frame(height: max(4, g.size.height * minutes[i] / maxM))
                        }
                    }
                    if showLetters, i < letters.count {
                        Text(letters[i])
                            .font(.caption2.weight(i == today ? .bold : .medium))
                            .foregroundStyle(i == today ? .primary : .secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily training minutes")
        .accessibilityValue(minutes.map { "\(Int($0))" }.joined(separator: ", "))
    }
}

struct RouteGlyph: Shape {
    let points: [[Double]]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let side = min(rect.width, rect.height)
        let ox = rect.midX - side / 2, oy = rect.midY - side / 2
        for (i, pt) in points.enumerated() where pt.count == 2 {
            let cg = CGPoint(x: ox + pt[0] * side, y: oy + pt[1] * side)
            if i == 0 { p.move(to: cg) } else { p.addLine(to: cg) }
        }
        return p
    }
}


struct WeekWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let entry: SnapshotEntry
    /// Lets the in-app debug gallery render a specific family.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryCircular: circular(s)
            case .accessoryRectangular: rectangular(s)
            case .accessoryInline: Text("\(Image(systemName: "figure.run")) \(s.weekDistanceValue) \(s.distanceUnit) this week")
            case .systemMedium: medium(s)
            default: small(s)
            }
        } else {
            EmptyWidgetView()
        }
    }

    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("This Week").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "figure.run").font(.caption.weight(.bold)).foregroundStyle(brand).widgetAccentable()
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(s.weekDistanceValue).font(.largeTitle.weight(.bold)).fontDesign(.rounded).minimumScaleFactor(0.6)
                Text(s.distanceUnit).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text("\(s.weekTimeText) · \(s.weekCount) workout\(s.weekCount == 1 ? "" : "s")")
                .font(.caption2).foregroundStyle(.secondary)
            DayBars(minutes: s.dailyMinutes, letters: s.dayLetters, today: s.todayIndex)
                .frame(maxHeight: .infinity)
        }
    }

    private func medium(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("This Week").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(s.weekDistanceValue).font(.largeTitle.weight(.bold)).fontDesign(.rounded)
                    Text(s.distanceUnit).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Label(s.weekTimeText, systemImage: "clock").font(.caption)
                Label(s.weekElevationText, systemImage: "mountain.2").font(.caption)
                if let g = s.goal {
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: min(1, g.progress)).tint(brand)
                        Text("\(Int((g.progress * 100).rounded()))% of \(g.targetText)").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Label("\(s.streakWeeks)-week streak", systemImage: "flame.fill").font(.caption).foregroundStyle(brand).widgetAccentable()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DayBars(minutes: s.dailyMinutes, letters: s.dayLetters, today: s.todayIndex)
                .frame(maxWidth: .infinity)
        }
    }

    private func circular(_ s: WidgetSnapshot) -> some View {
        Group {
            if let g = s.goal {
                Gauge(value: min(1, g.progress)) {
                    Image(systemName: "figure.run")
                } currentValueLabel: {
                    Text(s.weekDistanceValue).minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text(s.weekDistanceValue).font(.title3.weight(.bold)).fontDesign(.rounded).minimumScaleFactor(0.5)
                        Text(s.distanceUnit).font(.caption2)
                    }
                }
            }
        }
    }

    private func rectangular(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("This Week", systemImage: "figure.run").font(.headline).widgetAccentable()
            Text("\(s.weekDistanceValue) \(s.distanceUnit) · \(s.weekTimeText)")
            if let g = s.goal {
                Text("\(Int((g.progress * 100).rounded()))% of goal").foregroundStyle(.secondary)
            } else {
                Text("\(s.weekCount) workout\(s.weekCount == 1 ? "" : "s")").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


struct LastActivityWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let entry: SnapshotEntry
    /// Lets the in-app debug gallery render a specific family.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        if let a = entry.snapshot?.last {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label(a.title, systemImage: a.sportSymbol).font(.headline).widgetAccentable().lineLimit(1)
                    Text("\(a.primaryText) · \(a.timeText)")
                    Text(a.date, style: .relative).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium:
                HStack(spacing: 14) {
                    route(a).frame(maxWidth: .infinity, maxHeight: .infinity)
                    details(a, compact: false).frame(maxWidth: .infinity, alignment: .leading)
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    header(a)
                    if !a.route.isEmpty {
                        route(a).frame(maxHeight: .infinity)
                    } else {
                        Spacer(minLength: 0)
                    }
                    Text(a.primaryText).font(.title3.weight(.bold)).fontDesign(.rounded)
                    Text(a.secondaryText.isEmpty ? a.timeText : "\(a.secondaryText) · \(a.timeText)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        } else {
            EmptyWidgetView()
        }
    }

    private func header(_ a: WidgetSnapshot.LastActivity) -> some View {
        HStack(spacing: 5) {
            Image(systemName: a.sportSymbol).font(.caption.weight(.bold)).foregroundStyle(brand).widgetAccentable()
            Text(a.title).font(.caption.weight(.semibold)).lineLimit(1)
        }
    }

    @ViewBuilder private func route(_ a: WidgetSnapshot.LastActivity) -> some View {
        if a.route.count > 1 {
            RouteGlyph(points: a.route)
                .stroke(brand, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .widgetAccentable()
                .padding(4)
                .accessibilityLabel("Route of \(a.title)")
        } else {
            Image(systemName: a.sportSymbol)
                .font(.largeTitle).imageScale(.large)
                .foregroundStyle(brand.gradient)
        }
    }

    private func details(_ a: WidgetSnapshot.LastActivity, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            header(a)
            Text(a.date, format: .dateTime.weekday(.abbreviated).hour().minute())
                .font(.caption2).foregroundStyle(.secondary)
            Text(a.primaryText).font(.title.weight(.bold)).fontDesign(.rounded).minimumScaleFactor(0.7)
            if !a.secondaryText.isEmpty { Text(a.secondaryText).font(.caption.weight(.semibold)) }
            HStack(spacing: 8) {
                Label(a.timeText, systemImage: "clock")
                if let e = a.effort { Label("\(Int(e))", systemImage: "flame.fill").foregroundStyle(brand).widgetAccentable() }
            }
            .font(.caption2)
        }
    }
}


struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let entry: SnapshotEntry
    /// Lets the in-app debug gallery render a specific family.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        if let s = entry.snapshot {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 1) {
                    Label(s.statusTitle, systemImage: s.statusSymbol).font(.headline).widgetAccentable()
                    if let f = s.fitness, let fo = s.form {
                        Text("Fitness \(Int(f)) · Form \(Int(fo))")
                    }
                    Text("Effort this week \(Int(s.weekEffort))").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Training Status").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Label(s.statusTitle, systemImage: s.statusSymbol)
                        .font(.headline)
                        .foregroundStyle(brand).widgetAccentable()
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    HStack {
                        metric("Fitness", s.fitness)
                        metric("Fatigue", s.fatigue)
                        metric("Form", s.form)
                    }
                    Label("\(s.streakWeeks)-wk streak", systemImage: "flame.fill")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        } else {
            EmptyWidgetView()
        }
    }

    private func metric(_ name: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v.map { "\(Int($0))" } ?? "–").font(.title3.weight(.bold)).fontDesign(.rounded).monospacedDigit()
            Text(name).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

