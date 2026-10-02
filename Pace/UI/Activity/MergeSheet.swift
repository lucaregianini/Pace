import SwiftUI

struct MergeActivitySheet: View {
    let activity: ActivitySummary
    var onMerged: (UUID) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []

    var body: some View {
        let candidates = model.mergeCandidates(for: activity)
        let chosen = ([activity] + candidates.filter { selected.contains($0.id) }).sorted { $0.start < $1.start }
        let preview = MergeEngine.summary(id: UUID(), parts: chosen)
        NavigationStack {
            List {
                Section {
                    row(activity, selectable: false)
                } header: {
                    Text("This Workout")
                }

                Section {
                    if candidates.isEmpty {
                        Text("No other \(activity.sport.plural.lowercased()) within 12 hours of this one.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(candidates) { c in
                        Button {
                            if selected.contains(c.id) { selected.remove(c.id) } else { selected.insert(c.id) }
                        } label: {
                            row(c, selectable: true)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Merge With")
                } footer: {
                    Text("Same-sport workouts recorded within 12 hours.")
                }

                if chosen.count > 1 {
                    Section {
                        StatRow {
                            StatTile(label: "Distance", value: fmt.distance(preview.distance), unit: fmt.distLabel)
                            let ps = fmt.paceOrSpeed(preview.avgSpeed, sport: preview.sport)
                            StatTile(label: fmt.paceOrSpeedLabel(preview.sport), value: ps.0, unit: ps.1)
                            StatTile(label: "Moving Time", value: fmt.duration(preview.movingTime))
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Merged Result")
                    } footer: {
                        Text("Routes, heart rate, splits and charts are joined into one activity. The gap between workouts counts as a pause, and each original workout appears as a lap. Your Apple Health data isn't changed, and you can unmerge anytime.")
                    }
                }
            }
            .navigationTitle("Merge Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        if let id = model.merge(chosen) {
                            dismiss()
                            onMerged(id)
                        }
                    }
                    .disabled(chosen.count < 2)
                }
            }
            .onAppear {
                // Preselect workouts that look like an accidental split (within 2 hours).
                selected = Set(candidates.filter { abs($0.start.timeIntervalSince(activity.start)) < 2 * 3600 }.map(\.id))
            }
        }
    }

    private func row(_ a: ActivitySummary, selectable: Bool) -> some View {
        HStack(spacing: 12) {
            SportBadge(sport: a.sport, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title(for: a)).font(.subheadline.weight(.semibold))
                Text("\(a.start.formatted(date: .omitted, time: .shortened))–\(a.end.formatted(date: .omitted, time: .shortened)) · \(a.hasDistance ? fmt.distanceWithUnit(a.distance) : fmt.durationShort(a.movingTime))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if selectable {
                Image(systemName: selected.contains(a.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected.contains(a.id) ? Color.brand : Color.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selectable && selected.contains(a.id) ? .isSelected : [])
    }
}
