import SwiftUI

extension Color {
    static let brand = Color(red: 1.0, green: 0.34, blue: 0.0)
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
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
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
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill").font(.caption2)
            Text("\(Int(effort.rounded()))").font(.caption.weight(.bold)).monospacedDigit()
        }
        .foregroundStyle(EffortLevel.color(effort))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(EffortLevel.color(effort).opacity(0.15), in: Capsule())
        .accessibilityLabel("Relative effort \(Int(effort))")
    }
}

struct RankBadge: View {
    let rank: Int
    var body: some View {
        let color: Color = rank == 1 ? .yellow : rank == 2 ? Color(white: 0.7) : .brown
        HStack(spacing: 3) {
            Image(systemName: "trophy.fill")
            Text(rank == 1 ? "PR" : rank == 2 ? "2nd" : "3rd")
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(rank == 1 ? Color.black.opacity(0.75) : .white)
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
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 48, weight: .regular))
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

struct SportFilterBar: View {
    @Binding var selection: Sport?
    let sports: [Sport]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil, label: "All", symbol: "square.grid.2x2.fill")
                ForEach(sports) { s in chip(s, label: s.plural, symbol: s.symbol) }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    private func chip(_ s: Sport?, label: String, symbol: String) -> some View {
        let selected = selection == s
        return Button {
            withAnimation(.snappy) { selection = s }
        } label: {
            Label(label, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? AnyShapeStyle(Color.brand) : AnyShapeStyle(Color.cardBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AnalysisStatusView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let p = model.analysisProgress {
            HStack(spacing: 10) {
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

/// Draws a GPS track scaled into its frame (used for share cards and placeholders).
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

struct ActivityDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: ActivitySummary.self) { ActivityDetailView(activity: $0) }
            .navigationDestination(for: Segment.self) { SegmentDetailView(segment: $0) }
    }
}

extension View {
    func activityDestinations() -> some View { modifier(ActivityDestinations()) }
}
