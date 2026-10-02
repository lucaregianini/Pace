import SwiftUI
import MapKit

struct EditActivityView: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var gearID: UUID?
    @State private var rpe: Double = 0
    @State private var tag: ActivityTag?

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField(activity.defaultTitle, text: $title)
                }
                Section("Type") {
                    Picker("Tag", selection: $tag) {
                        Text("None").tag(ActivityTag?.none)
                        ForEach(ActivityTag.allCases) { Label($0.name, systemImage: $0.symbol).tag(Optional($0)) }
                    }
                }
                Section("Description") {
                    TextField("How did it feel?", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Perceived Exertion")
                            Spacer()
                            Text(rpe == 0 ? "Not set" : "\(Int(rpe)) · \(rpeLabel(Int(rpe)))")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $rpe, in: 0...10, step: 1)
                    }
                } footer: {
                    Text("Rate how hard this felt from 1 (very easy) to 10 (max effort).")
                }
                if activity.sport.tracksDistance {
                    Section("Gear") {
                        Picker("Gear", selection: $gearID) {
                            Text("Default").tag(UUID?.none)
                            ForEach(model.user.gear.filter { !$0.isRetired }) { g in
                                Label(g.name, systemImage: g.kind.symbol).tag(Optional(g.id))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Edit Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var a = model.annotation(for: activity.id)
                        a.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? nil : title
                        a.notes = notes.isEmpty ? nil : notes
                        a.perceivedExertion = rpe == 0 ? nil : Int(rpe)
                        a.gearID = gearID
                        a.tag = tag
                        model.setAnnotation(a, for: activity.id)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                let a = model.annotation(for: activity.id)
                title = a.title ?? ""
                notes = a.notes ?? ""
                gearID = a.gearID
                rpe = Double(a.perceivedExertion ?? 0)
                tag = a.tag
            }
        }
    }

    private func rpeLabel(_ v: Int) -> String {
        switch v {
        case 1...2: "Easy"
        case 3...4: "Moderate"
        case 5...6: "Hard"
        case 7...8: "Very Hard"
        default: "Max Effort"
        }
    }
}

// MARK: Export

/// Private data export (GPX file) — no social sharing or posting.
struct ExportActivityView: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var gpxURL: URL?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "doc.badge.arrow.up")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.brand)
                    .padding(.top, 24)
                Text("Export GPX").font(.title2.weight(.bold))
                Text("Saves this activity's route, elevation, timestamps and heart rate as a GPX file — for your own backups or to open in other tools.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let gpxURL {
                    ShareLink(item: gpxURL) {
                        Label("Save GPX File", systemImage: "square.and.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                } else {
                    ProgressView()
                }
                Spacer()
            }
            .padding(24)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { gpxURL = GPXExporter.write(title: model.title(for: activity), activity: activity, detail: detail) }
        }
        .presentationDetents([.medium])
    }
}

enum GPXExporter {
    static func write(title: String, activity: ActivitySummary, detail: ActivityDetail) -> URL? {
        let iso = ISO8601DateFormatter()
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Pace" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
          <metadata><name>\(escape(title))</name><time>\(iso.string(from: activity.start))</time></metadata>
          <trk><name>\(escape(title))</name><type>\(activity.sport.rawValue)</type><trkseg>

        """
        if detail.route.count > 1 {
            for p in detail.route {
                let time = iso.string(from: activity.start.addingTimeInterval(p.t))
                var ext = ""
                if let hr = SeriesMath.value(detail.heartRate, at: p.t), !detail.heartRate.isEmpty {
                    ext = "<extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>\(Int(hr))</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions>"
                }
                xml += String(format: "      <trkpt lat=\"%.7f\" lon=\"%.7f\"><ele>%.1f</ele><time>%@</time>%@</trkpt>\n",
                              p.lat, p.lon, p.alt, time, ext)
            }
        }
        xml += "    </trkseg></trk>\n</gpx>\n"
        let safe = title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        let name = "\(safe.isEmpty ? "activity" : safe)-\(activity.start.formatted(.iso8601.year().month().day())).gpx"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try xml.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

// MARK: Create segment

struct CreateSegmentView: View {
    let activity: ActivitySummary
    let detail: ActivityDetail
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @State private var startFrac = 0.2
    @State private var endFrac = 0.5
    @State private var name = ""

    private var total: Double { detail.route.last?.d ?? 0 }

    private var selection: [RoutePoint] {
        let d0 = total * min(startFrac, endFrac), d1 = total * max(startFrac, endFrac)
        return detail.route.filter { $0.d >= d0 && $0.d <= d1 }
    }

    var body: some View {
        let sel = selection
        let full = Geo.simplify(detail.route, epsilon: 3, lat: \.lat, lon: \.lon).map(\.coordinate)
        let selCoords = sel.map(\.coordinate)
        let dist = (sel.last?.d ?? 0) - (sel.first?.d ?? 0)
        let gain = SeriesMath.elevationGain(sel.map(\.alt), threshold: 1)
        let grade = dist > 0 ? ((sel.last?.alt ?? 0) - (sel.first?.alt ?? 0)) / dist * 100 : 0

        NavigationStack {
            Form {
                Section {
                    Map(initialPosition: .region(Geo.region(for: full, padding: 1.25)), interactionModes: [.zoom, .pan]) {
                        MapPolyline(coordinates: full).stroke(Color.gray.opacity(0.6), lineWidth: 3)
                        if selCoords.count > 1 {
                            MapPolyline(coordinates: selCoords)
                                .stroke(Color.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            Annotation("Start", coordinate: selCoords.first!, anchor: .center) { MapDot(color: .green) }
                            Annotation("End", coordinate: selCoords.last!, anchor: .center) { MapDot(color: .red) }
                        }
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .frame(height: 260)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    VStack(alignment: .leading) {
                        Text("Start · \(fmt.distanceWithUnit(total * startFrac))").font(.subheadline)
                        Slider(value: $startFrac, in: 0...1)
                    }
                    VStack(alignment: .leading) {
                        Text("End · \(fmt.distanceWithUnit(total * endFrac))").font(.subheadline)
                        Slider(value: $endFrac, in: 0...1)
                    }
                } header: {
                    Text("Choose the section")
                }
                Section {
                    LabeledContent("Distance", value: fmt.distanceWithUnit(dist))
                    LabeledContent("Elevation Gain", value: fmt.elevationWithUnit(gain))
                    LabeledContent("Average Grade", value: String(format: "%.1f%%", grade))
                    TextField("Segment name", text: $name)
                } footer: {
                    Text("Pace finds this segment in all your past and future \(activity.sport.plural.lowercased()) and ranks your efforts.")
                }
            }
            .navigationTitle("New Segment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let pts = Geo.simplify(sel, epsilon: 3, lat: \.lat, lon: \.lon).map { GeoPoint(lat: $0.lat, lon: $0.lon) }
                        let fallback = "\(model.title(for: activity)) Segment"
                        model.addSegment(Segment(name: name.isEmpty ? fallback : name, sport: activity.sport, points: pts,
                                                 distance: dist, elevationGain: gain, createdAt: Date(), sourceActivityID: activity.id))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(dist < 100)
                }
            }
        }
    }
}
