import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var connecting = false

    private let features: [(String, String, String)] = [
        ("clock.arrow.circlepath", "Your Entire History", "Imports every workout you've ever recorded with Apple Watch, plus every new one."),
        ("chart.xyaxis.line", "Deep Analysis, Free", "Splits, zones, Relative Effort, Fitness & Freshness, best efforts, segments and heatmaps."),
        ("lock.shield", "Private by Design", "Everything is computed on your iPhone. No account, no servers, no subscription."),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 16) {
                    Image(systemName: "figure.run")
                        .scaledFont(44, weight: .semibold, design: .default)
                        .foregroundStyle(.white)
                        .frame(width: 96, height: 96)
                        .background(
                            LinearGradient(colors: [Color(red: 1, green: 0.5, blue: 0.1), Color.brand, Color(red: 0.85, green: 0.15, blue: 0.1)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
                        )
                        .shadow(color: Color.brand.opacity(0.35), radius: 20, y: 10)
                    Text("Pace")
                        .scaledFont(44, weight: .bold, design: .rounded)
                    Text("Every workout, fully analyzed.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: 22) {
                    ForEach(features, id: \.1) { f in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: f.0)
                                .font(.title2)
                                .foregroundStyle(Color.brand)
                                .frame(width: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.1).font(.headline)
                                Text(f.2).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)

                if case .failed(let message) = model.phase {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                Button {
                    connecting = true
                    Task {
                        await model.connectHealth()
                        connecting = false
                    }
                } label: {
                    HStack {
                        if connecting { ProgressView().tint(.white) }
                        Text(connecting ? "Importing…" : "Connect Apple Health")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(connecting)

                Button("Explore with Sample Data") {
                    Task { await model.startDemo() }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)

                Text("On the next screen, tap “Turn On All” so Pace can read your workouts, routes and heart rate.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .background(.bar)
        }
    }
}
