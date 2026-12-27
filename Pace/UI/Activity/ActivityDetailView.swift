import SwiftUI
import MapKit

struct ActivityDetailView: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var detail: ActivityDetail?
    @State private var loaded = false
    @State private var showEdit = false
    @State private var showShare = false
    @State private var showSegment = false
    @State private var showFullMap = false
    @State private var showMerge = false
    @State private var confirmUnmerge = false
    @Environment(\.dismiss) private var dismissDetail
    @Environment(\.dynamicTypeSize) private var dts

    var body: some View {
        let a = activity
        ScrollView {
            VStack(spacing: 16) {
                if showsHero {
                    mapHero
                        .overlay(alignment: .bottom) {
                            if floatsSummary {
                                summary
                                    .padding(24)
                                    .floatingPanelBackground()
                                    .padding(.horizontal, 16)
                                    .allowsHitTesting(false)
                            }
                        }
                        .padding(.horizontal, -16)
                }

                header
                ActivityStatsGrid(activity: a, detail: detail)

                if let detail {
                    if Coach.isRace(a, model: model), detail.distance.count > 1 {
                        RaceReportCard(activity: a, detail: detail)
                    }
                    if a.sport == .run || (a.sport.usesPace && a.hasDistance), detail.distance.count > 1 {
                        RunAnalysisLinkCard(activity: a, detail: detail)
                    }
                    ActivityInsightsCard(activity: a, detail: detail)
                    if a.sport == .ride {
                        RidePowerCard(activity: a, detail: detail)
                        RideClimbsCard(activity: a, detail: detail)
                    }
                    if let zones = model.zoneSeconds(for: a.id), zones.reduce(0, +) > 60 {
                        EffortZonesCard(activity: a, zoneSeconds: zones)
                    }
                    PaceZonesCard(activity: a, detail: detail)
                    if a.hasDistance, detail.distance.count > 1 {
                        SplitsCard(activity: a, detail: detail)
                    }
                    if detail.laps.count > 1 {
                        LapsCard(activity: a, detail: detail)
                    }
                    AnalysisChartsCard(activity: a, detail: detail)
                    BestEffortsCard(activity: a)
                    PowerCurveCard(activity: a)
                    SegmentEffortsCard(activity: a)
                    MatchedActivitiesCard(activity: a)
                } else if !loaded {
                    SkeletonCard()
                    SkeletonCard(height: 240)
                } else {
                    Text("Detailed samples for this workout aren't available.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .card()
                }
                ActivityInfoCard(activity: a)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: showsHero ? .top : [])
        .background(Color.pageBackground)
        .navigationTitle(a.sport.name)
        .toolbar(removing: showsHero ? .title : nil)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit Activity", systemImage: "pencil") { showEdit = true }
                    Button("Merge with Another Workout", systemImage: "arrow.triangle.merge") { showMerge = true }
                    if model.mergeRecord(for: a.id) != nil {
                        Button("Unmerge", systemImage: "arrow.triangle.branch", role: .destructive) { confirmUnmerge = true }
                    }
                    Button("Export GPX", systemImage: "doc.badge.arrow.up") { showShare = true }
                        .disabled(detail == nil)
                    if detail?.hasRoute == true && a.sport.tracksDistance {
                        Button("Create Segment", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { showSegment = true }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .sheet(isPresented: $showEdit) { EditActivityView(activity: a) }
        .sheet(isPresented: $showMerge) {
            MergeActivitySheet(activity: a) { id in
                dismissDetail()
                model.openActivity(id)
            }
        }
        .confirmationDialog("Split this back into separate workouts?", isPresented: $confirmUnmerge, titleVisibility: .visible) {
            Button("Unmerge", role: .destructive) {
                model.unmerge(a)
                dismissDetail()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showShare) {
            if let detail { ExportActivityView(activity: a, detail: detail) }
        }
        .sheet(isPresented: $showSegment) {
            if let detail { CreateSegmentView(activity: a, detail: detail) }
        }
        .fullScreenCover(isPresented: $showFullMap) {
            if let detail { FullRouteMapView(activity: a, detail: detail) }
        }
        .task(id: a.id) {
            detail = await model.detail(for: a)
            withAnimation(.easeOut(duration: 0.25)) { loaded = true }
        }
    }

    /// Outdoor workouts open with the route edge to edge, behind the status bar.
    private var showsHero: Bool {
        guard activity.hasDistance, !activity.isIndoor else { return false }
        return loaded ? (detail?.route.count ?? 0) > 1 : true
    }

    /// The summary sits on glass over the map; at accessibility sizes it moves below so it can't cover the route.
    private var floatsSummary: Bool { showsHero && !dts.isAccessibilitySize }

    private var mapHero: some View {
        Button { showFullMap = true } label: {
            ZStack {
                if let route = detail?.route, route.count > 1 {
                    RoutePreviewMap(route: route, insets: EdgeInsets(top: 104, leading: 16, bottom: floatsSummary ? 256 : 72, trailing: 16))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                } else {
                    // The stored track sketches the route until the map is ready.
                    Color(.tertiarySystemFill)
                    RouteShape(points: (model.analyses[activity.id]?.track ?? []).map { .init(lat: $0.lat, lon: $0.lon) })
                        .stroke(Color.brand.opacity(0.4), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .padding(EdgeInsets(top: 128, leading: 48, bottom: floatsSummary ? 280 : 96, trailing: 48))
                }
            }
            .frame(height: floatsSummary ? 624 : 440)
            .clipped()
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Color.pageBackground.opacity(0), Color.pageBackground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 96)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .floatingControlBackground()
                    .padding(.trailing, 16)
                    .padding(.top, 120)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .disabled(detail == nil)
        .accessibilityLabel("Route map")
        .accessibilityHint("Opens the full-screen map")
    }

    /// Title, distance, time and pace.
    private var summary: some View {
        let a = activity
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title(for: a))
                    .font(.title2.weight(.bold))
                Label(a.start.formatted(.dateTime.weekday(.wide).month().day().year().hour().minute()), systemImage: a.sport.symbol)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if a.hasDistance {
                let pace = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
                HeroNumber(value: fmt.distance(a.distance), unit: fmt.distLabel, size: 64)
                StatRow(spacing: 16) {
                    StatTile(label: "Moving Time", value: fmt.duration(a.movingTime), large: true)
                    StatTile(label: "Avg \(fmt.paceOrSpeedLabel(a.sport))", value: pace.0, unit: pace.1, large: true)
                }
            } else {
                HeroNumber(value: fmt.duration(a.movingTime), size: 64)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        let a = activity
        let note = model.annotation(for: a.id)
        return VStack(alignment: .leading, spacing: 8) {
            if !floatsSummary { summary }
            if let parts = model.mergeParts(for: a.id) {
                Label("Merged from \(parts.count) workouts", systemImage: "arrow.triangle.merge")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.brand)
            }
            if let notes = note.notes, !notes.isEmpty {
                Text(notes).font(.body)
            }
            HStack(spacing: 8) {
                if let g = model.gear(for: a) {
                    Label(g.name, systemImage: g.kind.symbol)
                }
                if let rpe = note.perceivedExertion {
                    Label("RPE \(rpe)/10", systemImage: "gauge.with.dots.needle.67percent")
                }
                if let temp = a.temperature {
                    Label(fmt.temperature(temp), systemImage: "thermometer.medium")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

struct ActivityStatsGrid: View {
    let activity: ActivitySummary
    let detail: ActivityDetail?
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let items = stats
        if !items.isEmpty { LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, s in
                StatTile(label: s.0, value: s.1, unit: s.2)
            }
        }
        .card() }
    }

    /// Distance, time and average pace lead the page header, so they aren't repeated here.
    private var stats: [(String, String, String?)] {
        let a = activity
        var out: [(String, String, String?)] = []
        if a.elapsedTime - a.movingTime > 30 {
            out.append(("Elapsed Time", fmt.duration(a.elapsedTime), nil))
        }
        if let e = model.elevation(for: a), a.hasDistance, !a.isIndoor {
            out.append(("Elevation", fmt.elevation(e), fmt.elevLabel))
        }
        if a.sport == .run, let detail, detail.hasRoute, let gap = Analyzer.gapSpeed(detail, unit: fmt.distUnit) {
            out.append(("GAP", fmt.pace(gap), "/\(fmt.distLabel)"))
        }
        if let max = model.analyses[a.id]?.maxSpeed, a.hasDistance {
            let ps = fmt.paceOrSpeed(max, sport: a.sport)
            out.append((a.sport.usesPace ? "Best Pace" : "Max Speed", ps.0, ps.1))
        }
        if let hr = a.avgHR { out.append(("Avg HR", "\(Int(hr.rounded()))", "bpm")) }
        if let hr = a.maxHR { out.append(("Max HR", "\(Int(hr.rounded()))", "bpm")) }
        if let c = a.avgCadence, c > 0 { out.append(("Cadence", "\(Int(c.rounded()))", a.sport == .ride ? "rpm" : "spm")) }
        if let p = a.avgPower, p > 0 { out.append(("Avg Power", "\(Int(p.rounded()))", "W")) }
        if let e = model.insights.effort[a.id] { out.append(("Rel. Effort", "\(Int(e.rounded()))", nil)) }
        if let kcal = a.energy { out.append(("Calories", "\(Int(kcal.rounded()))", "kcal")) }
        // Keep full rows of three; the lowest-priority stats are last and get trimmed first.
        let full = max(3, out.count - out.count % 3)
        return Array(out.prefix(full))
    }
}
