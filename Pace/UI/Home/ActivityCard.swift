import SwiftUI

struct ActivityCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let a = activity
        let track = model.analyses[a.id]?.track ?? []
        let prs = prCount
        let showsMap = track.count > 1 && !a.isIndoor

        VStack(alignment: .leading, spacing: 0) {
            if showsMap {
                RouteSnapshotView(id: a.id, track: track)
                    .frame(height: 200)
                    .overlay(alignment: .topTrailing) {
                        if let e = model.insights.effort[a.id] { EffortPill(effort: e, floating: true).padding(12) }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.title(for: a))
                            .font(.headline)
                            .lineLimit(2)
                        Label(a.start.relativeDay, systemImage: a.sport.symbol)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if !showsMap, let e = model.insights.effort[a.id] { EffortPill(effort: e) }
                }

                let lead = stats.first
                StatRow(spacing: 16) {
                    if let lead {
                        HeroNumber(value: lead.1, unit: lead.2, size: 34)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("\(lead.0) \(lead.1) \(lead.2 ?? "")")
                    }
                    ForEach(Array(stats.dropFirst().enumerated()), id: \.offset) { _, s in
                        StatTile(label: s.0, value: s.1, unit: s.2)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                if prs > 0 || model.annotation(for: a.id).tag != nil {
                    HStack(spacing: 12) {
                        if let tag = model.annotation(for: a.id).tag {
                            Label(tag.name, systemImage: tag.symbol)
                                .foregroundStyle(.secondary)
                        }
                        if prs > 0 {
                            Label(prs == 1 ? "1 personal record" : "\(prs) achievements", systemImage: "trophy.fill")
                                .foregroundStyle(Color.brand)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
            .padding(16)
        }
        .card(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
    }

    private var prCount: Int {
        guard let an = model.analyses[activity.id] else { return 0 }
        return an.bestEfforts.keys.filter { model.insights.rank(effort: $0, activity: activity.id) != nil }.count
    }

    private var stats: [(String, String, String?)] {
        let a = activity
        var out: [(String, String, String?)] = []
        if a.hasDistance {
            out.append(("Distance", fmt.distance(a.distance), fmt.distLabel))
            let ps = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
            out.append((fmt.paceOrSpeedLabel(a.sport), ps.0, ps.1))
        }
        out.append(("Time", fmt.duration(a.movingTime), nil))
        if !a.hasDistance {
            if let hr = a.avgHR { out.append(("Avg HR", "\(Int(hr))", "bpm")) }
            if let kcal = a.energy { out.append(("Calories", "\(Int(kcal))", nil)) }
        }
        return Array(out.prefix(3))
    }
}
