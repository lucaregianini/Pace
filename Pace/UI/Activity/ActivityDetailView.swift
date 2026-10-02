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

    var body: some View {
        let a = activity
        ScrollView {
            VStack(spacing: 16) {
                if let route = detail?.route, route.count > 1, !a.isIndoor {
                    Button { showFullMap = true } label: {
                        RoutePreviewMap(route: route)
                            .allowsHitTesting(false)
                            .frame(height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 44, height: 44)
                                    .background(.regularMaterial, in: Circle())
                                    .padding(10)
                                    .accessibilityHidden(true)
                            }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Route map")
                    .accessibilityHint("Opens the full-screen map")
                } else if !loaded, a.hasDistance, !a.isIndoor {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(.tertiarySystemFill))
                        .frame(height: 300)
                        .overlay(ProgressView())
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
                    ProgressView().padding(40)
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
        .background(Color.pageBackground)
        .navigationTitle(a.sport.name)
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
            loaded = true
        }
    }

    private var header: some View {
        let a = activity
        let note = model.annotation(for: a.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                SportBadge(sport: a.sport, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.start.formatted(.dateTime.weekday(.wide).month().day().year().hour().minute()))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(model.title(for: a))
                        .font(.title2.weight(.bold))
                }
            }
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
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, s in
                StatTile(label: s.0, value: s.1, unit: s.2)
            }
        }
        .card()
    }

    private var stats: [(String, String, String?)] {
        let a = activity
        var out: [(String, String, String?)] = []
        if a.hasDistance {
            out.append(("Distance", fmt.distance(a.distance), fmt.distLabel))
            let ps = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
            out.append(("Avg \(fmt.paceOrSpeedLabel(a.sport))", ps.0, ps.1))
        }
        out.append(("Moving Time", fmt.duration(a.movingTime), nil))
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
