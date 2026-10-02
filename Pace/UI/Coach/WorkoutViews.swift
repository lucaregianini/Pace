import SwiftUI

struct WorkoutKindBadge: View {
    let kind: WorkoutKind
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(kind.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension Fmt {
    func paceRange(_ fast: Double?, _ slow: Double?) -> String? {
        guard let fast, let slow, fast > 0, slow > 0 else { return nil }
        return "\(pace(fast))–\(pace(slow)) /\(distLabel)"
    }
}

/// Step-by-step structure of a workout.
struct WorkoutStepsView: View {
    let workout: PlannedWorkout
    @Environment(\.fmt) private var fmt

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(workout.steps.enumerated()), id: \.element.id) { i, s in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(color(s)).frame(width: 12, height: 12).padding(.top, 4)
                        if i < workout.steps.count - 1 {
                            Rectangle().fill(Color(.separator)).frame(width: 2).frame(maxHeight: .infinity)
                        }
                    }
                    .frame(width: 12)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title(s)).font(.subheadline.weight(.semibold))
                        if let range = fmt.paceRange(s.fast, s.slow) {
                            Label(range, systemImage: "speedometer").font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            if let z = s.zone {
                                Label("Zone \(z)", systemImage: "heart.fill").font(.caption).foregroundStyle(HRZones.colors[max(0, min(4, z - 1))])
                            }
                            if let r = s.recoveryText {
                                Label(r, systemImage: "arrow.uturn.backward").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.bottom, 14)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func color(_ s: WorkoutStep) -> Color {
        switch s.kind {
        case .warmup, .cooldown: .secondary
        case .run: workout.kind.color
        case .work: .brand
        }
    }

    private func title(_ s: WorkoutStep) -> String {
        let amount: String
        if let d = s.distance { amount = fmt.shortDistance(d) }
        else if let t = s.duration { amount = t < 120 ? "\(Int(t)) s" : fmt.durationShort(t) }
        else { amount = "" }
        let reps = s.repeats > 1 ? "\(s.repeats) × " : ""
        return "\(s.label) · \(reps)\(amount)"
    }
}

/// Full view of a planned or suggested workout.
struct WorkoutDetailContent: View {
    let workout: PlannedWorkout
    var completed: ActivitySummary?
    @Environment(\.fmt) private var fmt

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    WorkoutKindBadge(kind: workout.kind, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(workout.date.formatted(.dateTime.weekday(.wide).month().day()))
                            .font(.footnote).foregroundStyle(.secondary)
                        Text(workout.title).font(.title2.weight(.bold))
                    }
                }
                if workout.kind != .rest {
                    StatRow {
                        StatTile(label: "Distance", value: fmt.distance(workout.distance, decimals: 1), unit: fmt.distLabel)
                        if let fast = workout.fast, let slow = workout.slow {
                            StatTile(label: "Target Pace", value: "\(fmt.pace(fast))–\(fmt.pace(slow))", unit: "/\(fmt.distLabel)")
                            StatTile(label: "Est. Time", value: fmt.durationShort(workout.distance / ((fast + slow) / 2)))
                        }
                    }
                }
                Text(workout.purpose).font(.subheadline).foregroundStyle(.secondary)
            }
            .card()

            if !workout.steps.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeader("Structure")
                    WorkoutStepsView(workout: workout)
                }
                .card()
            }

            if let a = completed {
                NavigationLink(value: a) {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Completed").font(.headline)
                            let ps = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
                            Text("\(fmt.distanceWithUnit(a.distance)) · \(ps.0) \(ps.1) · \(fmt.duration(a.movingTime))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .card()
                }
                .buttonStyle(.pressable)
            }
        }
    }
}

struct PlannedWorkoutView: View {
    let workout: PlannedWorkout
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            WorkoutDetailContent(workout: workout, completed: Coach.completedRun(for: workout, model: model))
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
        .background(Color.pageBackground)
        .navigationTitle(workout.kind.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
