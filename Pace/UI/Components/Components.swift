import SwiftUI

extension Color {
    static let pageBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }

    /// Fixed-design hero numbers that still scale with Dynamic Type.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .bold, design: Font.Design = .rounded) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design))
    }
}

struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: size >= 28 ? .largeTitle : .title3)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

/// Dims cards and chips while pressed (plain styles give no tap feedback).
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

/// A row of stat tiles that stacks vertically at accessibility text sizes instead of truncating.
struct StatRow<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var dts

    var body: some View {
        let layout = dts.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
        layout { content }
    }
}

struct CardHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = EmptyView()
    }
}

/// The one number a card or screen is about, with its unit.
struct HeroNumber: View {
    let value: String
    var unit: String?
    var size: CGFloat = 48

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .scaledFont(size)
                .monospacedDigit()
                .contentTransition(.numericText())
            if let unit {
                Text(unit).font(.title3.weight(.semibold)).fontDesign(.rounded).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Card-shaped placeholder shown while content loads, so the layout doesn't jump.
struct SkeletonCard: View {
    var height: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            bar(width: 160)
            bar(width: 96)
            Spacer(minLength: 0)
        }
        .frame(height: height)
        .card()
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat) -> some View {
        Capsule().fill(Color(.tertiarySystemFill)).frame(width: width, height: 16)
    }
}

extension View {
    /// Floating controls only: Liquid Glass where available, material on earlier systems.
    @ViewBuilder
    func floatingControlBackground() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.clear.interactive(), in: .circle)
        } else {
            background(.regularMaterial, in: Circle())
        }
    }

    /// Liquid Glass buttons, with the closest system style on earlier versions.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// A selectable glass chip; the selected one takes the brand tint.
    @ViewBuilder
    func glassChip(selected: Bool, cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            glassEffect(selected ? .regular.tint(.brand).interactive() : .clear.interactive(), in: shape)
        } else {
            background(selected ? AnyShapeStyle(Color.brand) : AnyShapeStyle(Color.cardBackground), in: shape)
        }
    }

    /// A small glass label floating over a map.
    @ViewBuilder
    func glassLabel() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.clear.tint(.glassVeil), in: .capsule)
        } else {
            background(.regularMaterial, in: Capsule())
        }
    }

    /// Floating panels over a map.
    @ViewBuilder
    func floatingPanelBackground() -> some View {
        if #available(iOS 26.0, *) {
            // Clear glass shows more behind it, so secondary text gets a stronger tone.
            foregroundStyle(.primary, Color.primary.opacity(0.8))
                .glassEffect(.clear.tint(.glassVeil), in: .rect(cornerRadius: 32))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        }
    }

    /// Opens a screen out of the card that was tapped (interruptible, swipe down to return).
    @ViewBuilder
    func zoomDestination(id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var unit: String? = nil
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(large ? .title2.weight(.semibold) : .title3.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit {
                    Text(unit).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct SportBadge: View {
    let sport: Sport
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: sport.symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(sport.color.gradient, in: Circle())
            .accessibilityLabel(sport.name)
    }
}

struct EffortPill: View {
    let effort: Double
    /// Glass when it floats over a map, tinted fill on a plain card.
    var floating = false

    var body: some View {
        let label = HStack(spacing: 4) {
            Image(systemName: "flame.fill").font(.caption2)
            Text("\(Int(effort.rounded()))").font(.caption.weight(.bold)).monospacedDigit()
        }
        Group {
            if floating {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").font(.caption2).foregroundStyle(EffortLevel.color(effort))
                    Text("\(Int(effort.rounded()))").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassLabel()
            } else {
                label
                    .foregroundStyle(EffortLevel.color(effort))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(EffortLevel.color(effort).opacity(0.15), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Relative effort \(Int(effort))")
    }
}

struct RankBadge: View {
    let rank: Int
    var body: some View {
        let color: Color = rank == 1 ? .yellow : rank == 2 ? Color(white: 0.7) : .brown
        HStack(spacing: 4) {
            Image(systemName: "trophy.fill")
            Text(rank == 1 ? "PR" : rank == 2 ? "2nd" : "3rd")
        }
        .lineLimit(1)
        .fixedSize()
        .font(.caption2.weight(.bold))
        .foregroundStyle(rank == 3 ? Color.white : Color.black.opacity(0.78))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.gradient, in: Capsule())
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .scaledFont(48, weight: .regular, design: .default)
                .foregroundStyle(.tertiary)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }
}

struct AnalysisStatusView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let p = model.analysisProgress {
            HStack(spacing: 12) {
                ProgressView(value: p).progressViewStyle(.circular).controlSize(.small)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Analyzing your history").font(.subheadline.weight(.semibold))
                    Text("\(model.analysisRemaining) workouts left · \(Int(p * 100))%")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
            }
            .card(padding: 12)
        }
    }
}

/// Draws a GPS track scaled into its frame (used for placeholders).
struct RouteShape: Shape {
    let points: [CLLocationCoordinate2DWrapper]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        let lats = points.map(\.lat), lons = points.map(\.lon)
        let minLat = lats.min()!, maxLat = lats.max()!, minLon = lons.min()!, maxLon = lons.max()!
        let cosLat = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * cosLat, 1e-6), h = max(maxLat - minLat, 1e-6)
        let scale = min(rect.width / w, rect.height / h)
        let ox = rect.midX - w * scale / 2, oy = rect.midY + h * scale / 2
        for (i, p) in points.enumerated() {
            let pt = CGPoint(x: ox + (p.lon - minLon) * cosLat * scale, y: oy - (p.lat - minLat) * scale)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}

/// Value-based destinations for screens pushed inside a tab's stack. Every push uses a value so
/// SwiftUI keeps one consistent path; mixing view-based links with value links pops screens unexpectedly.
enum Route: Hashable {
    case bestEffort(EffortDefinition, Sport)
    case racePredictor
    case healthTrend(TrendKind)
    case trainingLog, goals, segments, yearInSport, gear, settings
    case plan
    case plannedWorkout(PlannedWorkout)
    case racePacing
    case weeklyReview(Date)
}

struct ActivityDestinations: ViewModifier {
    var zoom: Namespace.ID?

    func body(content: Content) -> some View {
        content
            .navigationDestination(for: ActivitySummary.self) { ActivityDetailView(activity: $0).zoomDestination(id: $0.id, in: zoom) }
            .navigationDestination(for: Segment.self) { SegmentDetailView(segment: $0) }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .bestEffort(let effort, let sport): BestEffortHistoryView(effort: effort, sport: sport)
                case .racePredictor: RacePredictorView()
                case .healthTrend(let kind): HealthTrendDetailView(kind: kind)
                case .trainingLog: TrainingLogView()
                case .goals: GoalsView()
                case .segments: SegmentsListView()
                case .yearInSport: YearInSportView()
                case .gear: GearListView()
                case .settings: SettingsView()
                case .plan: PlanView()
                case .plannedWorkout(let w): PlannedWorkoutView(workout: w)
                case .racePacing: RacePacingView()
                case .weeklyReview(let d): WeeklyReviewView(date: d)
                }
            }
    }
}

extension View {
    func activityDestinations(zoom: Namespace.ID? = nil) -> some View { modifier(ActivityDestinations(zoom: zoom)) }
}

private extension Color {
    /// A light veil in clear glass: keeps text readable over a map without frosting it.
    /// Clear glass already brightens light maps, so light mode needs almost none.
    static let glassVeil = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.4) : UIColor(white: 1, alpha: 0.06)
    })
}
