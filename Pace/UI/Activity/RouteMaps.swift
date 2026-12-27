import SwiftUI
import MapKit

enum RouteColoring: String, CaseIterable, Identifiable {
    case plain, pace, heartRate, elevation
    var id: String { rawValue }
    var name: String {
        switch self {
        case .plain: "Route"
        case .pace: "Pace"
        case .heartRate: "Heart Rate"
        case .elevation: "Elevation"
        }
    }
}

struct ColoredSegment: Identifiable {
    let id: Int
    let coords: [CLLocationCoordinate2D]
    let color: Color
}

enum RouteStyler {
    static func segments(_ detail: ActivityDetail, mode: RouteColoring) -> [ColoredSegment] {
        let route = detail.route
        guard route.count > 1 else { return [] }
        if mode == .plain {
            let simple = Geo.simplify(route, epsilon: 2, lat: \.lat, lon: \.lon)
            return [ColoredSegment(id: 0, coords: simple.map(\.coordinate), color: .brand)]
        }
        let chunk = max(2, route.count / 140)
        var values: [Double] = []
        var ranges: [Range<Int>] = []
        var i = 0
        while i < route.count - 1 {
            let end = min(route.count, i + chunk + 1)
            ranges.append(i..<end)
            let mid = route[(i + end - 1) / 2]
            let v: Double = switch mode {
            case .pace: SeriesMath.value(detail.speed, at: mid.t) ?? 0
            case .heartRate: SeriesMath.value(detail.heartRate, at: mid.t) ?? 0
            default: mid.alt
            }
            values.append(v)
            i = end - 1
        }
        let lo = SeriesMath.percentile(values, 0.05) ?? 0
        let hi = SeriesMath.percentile(values, 0.95) ?? 1
        return ranges.enumerated().map { idx, r in
            let f = hi > lo ? max(0, min(1, (values[idx] - lo) / (hi - lo))) : 0.5
            return ColoredSegment(id: idx, coords: route[r].map(\.coordinate), color: color(f, mode: mode))
        }
    }

    static func color(_ f: Double, mode: RouteColoring) -> Color {
        switch mode {
        case .pace: Color(hue: 0.62 - 0.62 * f, saturation: 0.85, brightness: 0.95)
        case .heartRate: Color(hue: 0.33 - 0.33 * f, saturation: 0.85, brightness: 0.92)
        case .elevation: Color(hue: 0.55 - 0.47 * f, saturation: 0.8, brightness: 0.9)
        case .plain: .brand
        }
    }

    static func legend(_ mode: RouteColoring) -> (String, String) {
        switch mode {
        case .pace: ("Slower", "Faster")
        case .heartRate: ("Lower", "Higher")
        case .elevation: ("Low", "High")
        case .plain: ("", "")
        }
    }
}

struct RoutePreviewMap: View {
    let route: [RoutePoint]
    /// Space covered by bars or text, so the route stays centered in the visible part.
    var insets = EdgeInsets()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let coords = Geo.simplify(route, epsilon: 2, lat: \.lat, lon: \.lon).map(\.coordinate)
        Map(initialPosition: .region(Geo.region(for: coords, padding: 1.3)), interactionModes: []) {
            MapPolyline(coordinates: coords)
                .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: coords)
                .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let s = coords.first {
                Annotation("Start", coordinate: s, anchor: .center) { MapDot(color: .green) }
                    .annotationTitles(.hidden)
            }
            if let e = coords.last {
                Annotation("Finish", coordinate: e, anchor: .center) { MapDot(color: .red) }
                    .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: scheme == .dark ? .muted : .automatic, pointsOfInterest: .excludingAll))
        .safeAreaPadding(insets)
    }
}

struct MapDot: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .shadow(radius: 2)
    }
}

struct FullRouteMapView: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.fmt) private var fmt
    @State private var mode: RouteColoring = .pace
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        let segments = RouteStyler.segments(detail, mode: mode)
        let markers = distanceMarkers
        Map(position: $position) {
            ForEach(segments) { seg in
                MapPolyline(coordinates: seg.coords)
                    .stroke(seg.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            ForEach(markers, id: \.0) { m in
                Annotation("\(m.0)", coordinate: m.1, anchor: .center) {
                    Text("\(m.0)")
                        .scaledFont(10, weight: .bold, design: .rounded)
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Color.black.opacity(0.75), in: Circle())
                }
                .annotationTitles(.hidden)
            }
            if let s = detail.route.first {
                Annotation("Start", coordinate: s.coordinate, anchor: .center) { MapDot(color: .green) }
            }
            if let e = detail.route.last {
                Annotation("Finish", coordinate: e.coordinate, anchor: .center) { MapDot(color: .red) }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: scheme == .dark ? .muted : .automatic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
            MapPitchToggle()
        }
        .onAppear {
            position = .region(Geo.region(for: detail.route.map(\.coordinate), padding: 1.4))
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.pressable)
                .floatingControlBackground()
                .accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, 16)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                Picker("Color by", selection: $mode) {
                    ForEach(RouteColoring.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                if mode != .plain {
                    let l = RouteStyler.legend(mode)
                    HStack(spacing: 8) {
                        Text(l.0)
                        LinearGradient(colors: (0...6).map { RouteStyler.color(Double($0) / 6, mode: mode) },
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(height: 6)
                            .clipShape(Capsule())
                        Text(l.1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .floatingPanelBackground()
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private var distanceMarkers: [(Int, CLLocationCoordinate2D)] {
        var out: [(Int, CLLocationCoordinate2D)] = []
        var next = 1
        for p in detail.route where p.d >= Double(next) * fmt.distUnit {
            out.append((next, p.coordinate))
            next += 1
            if out.count > 60 { break }
        }
        return out
    }
}
