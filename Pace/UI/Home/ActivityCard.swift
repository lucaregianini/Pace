import SwiftUI

struct ActivityCard: View {
    let activity: ActivitySummary
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let a = activity
        let track = model.analyses[a.id]?.track ?? []
        let prs = prCount

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                SportBadge(sport: a.sport, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title(for: a))
                        .font(.headline)
                        .lineLimit(2)
                    Text(a.start.relativeDay)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let e = model.insights.effort[a.id] { EffortPill(effort: e) }
            }

            StatRow(spacing: 12) {
                ForEach(Array(stats.enumerated()), id: \.offset) { _, s in
                    StatTile(label: s.0, value: s.1, unit: s.2)
                }
            }

            if prs > 0 || model.annotation(for: a.id).tag != nil {
                HStack(spacing: 12) {
                    if let tag = model.annotation(for: a.id).tag {
                        Label(tag.name, systemImage: tag.symbol)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    if prs > 0 {
                        Label(prs == 1 ? "1 personal record" : "\(prs) achievements", systemImage: "trophy.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.brand)
                    }
                }
            }

            if track.count > 1 && !a.isIndoor {
                RouteSnapshotView(id: a.id, track: track)
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .card()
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
