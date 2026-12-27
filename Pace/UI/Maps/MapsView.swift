import SwiftUI
import MapKit

struct MapsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var sport: Sport?
    @State private var year: Int?
    @State private var position: MapCameraPosition = .automatic
    @State private var didFrame = false

    private var years: [Int] {
        Array(Set(model.activities.map { Calendar.current.component(.year, from: $0.start) })).sorted(by: >)
    }

    var body: some View {
        let lines = model.heatmapLines(sport: sport, year: year)
        let coordLines = lines.map { $0.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } }
        let color = sport?.color ?? Color(red: 0.25, green: 0.95, blue: 0.82)

        NavigationStack {
            Map(position: $position) {
                ForEach(coordLines.indices, id: \.self) { i in
                    MapPolyline(coordinates: coordLines[i])
                        .stroke(color.opacity(0.45), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(lines.count)")
                                .scaledFont(34).monospacedDigit().contentTransition(.numericText())
                            Text(lines.count == 1 ? "activity mapped" : "activities mapped")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer()
                        NavigationLink(value: Route.segments) {
                            Label("Segments", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Color.brand, in: Capsule())
                                .foregroundStyle(Color.onBrand)
                        }
                        .buttonStyle(.pressable)
                    }
                    HStack(spacing: 8) {
                        Menu {
                            Picker("Sport", selection: $sport) {
                                Text("All Sports").tag(Sport?.none)
                                ForEach(model.availableSports.filter(\.tracksDistance)) { s in
                                    Label(s.plural, systemImage: s.symbol).tag(Optional(s))
                                }
                            }
                        } label: {
                            filterLabel(sport?.plural ?? "All Sports", sport?.symbol ?? "figure.mixed.cardio")
                        }
                        Menu {
                            Picker("Year", selection: $year) {
                                Text("All Time").tag(Int?.none)
                                ForEach(years, id: \.self) { Text(String($0)).tag(Optional($0)) }
                            }
                        } label: {
                            filterLabel(year.map { String($0) } ?? "All Time", "calendar")
                        }
                    }
                }
                .foregroundStyle(.primary)
                .animation(.snappy, value: lines.count)
                .padding(16)
                .floatingPanelBackground()
                // The heatmap is always dark, so the panel over it is too.
                .environment(\.colorScheme, .dark)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .overlay {
                if lines.isEmpty {
                    EmptyStateView(symbol: "map", title: model.analysisProgress != nil ? "Building Your Heatmap" : "No Routes Yet",
                                   message: "Outdoor activities with GPS appear here, layered into your personal heatmap.")
                        .floatingPanelBackground()
                        .padding(32)
                }
            }
            .onAppear { frame(coordLines) }
            .onChange(of: sport) { _, _ in frame(model.heatmapLines(sport: sport, year: year).map { $0.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } }, force: true) }
            .onChange(of: lines.count) { _, _ in frame(coordLines) }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .activityDestinations()
        }
    }

    private func filterLabel(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    /// Frames the area you train in most (robust to the odd vacation run far away).
    private func frame(_ lines: [[CLLocationCoordinate2D]], force: Bool = false) {
        guard !lines.isEmpty, force || !didFrame else { return }
        let starts = lines.compactMap(\.first)
        let lats = starts.map(\.latitude).sorted(), lons = starts.map(\.longitude).sorted()
        let medLat = lats[lats.count / 2], medLon = lons[lons.count / 2]
        let local = lines.filter { l in
            guard let f = l.first else { return false }
            return Geo.fastDistance(f.latitude, f.longitude, medLat, medLon) < 60_000
        }
        let pts = local.flatMap { $0 }
        guard !pts.isEmpty else { return }
        didFrame = true
        withAnimation(.easeInOut) { position = .region(Geo.region(for: pts, padding: 1.1)) }
    }
}

struct SegmentsListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        List {
            ForEach(model.user.segments) { seg in
                let efforts = model.efforts(for: seg)
                NavigationLink(value: seg) {
                    HStack(spacing: 12) {
                        SportBadge(sport: seg.sport, size: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(seg.name).font(.headline)
                            Text("\(fmt.distanceWithUnit(seg.distance)) · \(fmt.elevationWithUnit(seg.elevationGain)) gain · \(efforts.count) efforts")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let best = efforts.first {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("PR").font(.caption2.weight(.bold)).foregroundStyle(Color.brand)
                                Text(fmt.duration(best.elapsed)).font(.subheadline.monospacedDigit())
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .onDelete { idx in
                for i in idx { model.deleteSegment(model.user.segments[i].id) }
            }
        }
        .overlay {
            if model.user.segments.isEmpty {
                ContentUnavailableView("No Segments Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                       description: Text("Open any outdoor activity, tap ••• and choose Create Segment. Pace finds every time you've run or ridden it and ranks your efforts."))
            }
        }
        .navigationTitle("Segments")
    }
}

struct SegmentDetailView: View {
    let segment: Segment
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let efforts = model.efforts(for: segment)
        let coords = segment.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let grade = segment.distance > 0 ? segment.elevationGain / segment.distance * 100 : 0
        ScrollView {
            VStack(spacing: 16) {
                Map(initialPosition: .region(Geo.region(for: coords, padding: 1.4)), interactionModes: [.zoom, .pan]) {
                    MapPolyline(coordinates: coords).stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    if let s = coords.first { Annotation("Start", coordinate: s, anchor: .center) { MapDot(color: .green) } }
                    if let e = coords.last { Annotation("End", coordinate: e, anchor: .center) { MapDot(color: .red) } }
                }
                .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
                .frame(height: 280)
                .padding(.horizontal, -16)

                if let best = efforts.first {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your Best").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        HeroNumber(value: fmt.duration(best.elapsed), size: 56)
                        Text(best.date.formatted(date: .long, time: .omitted)).font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }

                StatRow {
                    StatTile(label: "Distance", value: fmt.distance(segment.distance), unit: fmt.distLabel)
                    StatTile(label: "Elev Gain", value: fmt.elevation(segment.elevationGain), unit: fmt.elevLabel)
                    StatTile(label: "Avg Grade", value: String(format: "%.1f", grade), unit: "%")
                    StatTile(label: "Efforts", value: "\(efforts.count)")
                }
                .card()

                if efforts.count > 1 {
                    VStack(alignment: .leading, spacing: 12) {
                        CardHeader("Progress", subtitle: "Every effort over time")
                        EffortTrendChart(points: efforts.map { ($0.date, $0.elapsed) }, best: efforts.first?.elapsed)
                    }
                    .card()
                }

                VStack(alignment: .leading, spacing: 12) {
                    CardHeader("Your Leaderboard")
                    if efforts.isEmpty {
                        Text("No matching efforts yet.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(Array(efforts.prefix(25).enumerated()), id: \.element.id) { i, e in
                        if let a = model.activity(e.activityID) {
                            NavigationLink(value: a) {
                                HStack {
                                    Text("\(i + 1)")
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .frame(width: 28, alignment: .leading)
                                        .foregroundStyle(i == 0 ? Color.brand : .primary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline)
                                        Text(fmt.paceOrSpeed(segment.distance / e.elapsed, sport: segment.sport).0 + fmt.paceOrSpeed(segment.distance / e.elapsed, sport: segment.sport).1)
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(fmt.duration(e.elapsed)).font(.subheadline.weight(.semibold).monospacedDigit())
                                    Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption).foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            Divider()
                        }
                    }
                }
                .card()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.pageBackground)
        .navigationTitle(segment.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
