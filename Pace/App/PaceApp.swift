import SwiftUI

@main
struct PaceApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.user.hasOnboarded {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
        .environment(\.fmt, Fmt(units: model.user.units))
        .tint(.brand)
        #if DEBUG && targetEnvironment(simulator)
        .task {
            if ProcessInfo.processInfo.arguments.contains("-seedHealth") {
                do { try await HealthSeeder.seed() } catch { print("Seeding failed: \(error)") }
                await model.refresh(force: true)
            }
        }
        #endif
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Picks up new workouts every time the app comes to the foreground.
            if phase == .active, model.user.hasOnboarded {
                Task { await model.refresh() }
            }
        }
    }
}

struct MainTabView: View {
    @State private var tab = MainTabView.initialTab

    static var initialTab: Int {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        return 0
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: 0) { HomeView() }
            Tab("Training", systemImage: "chart.line.uptrend.xyaxis", value: 1) { TrainingView() }
            Tab("Maps", systemImage: "map.fill", value: 2) { MapsView() }
            Tab("Records", systemImage: "trophy.fill", value: 3) { RecordsView() }
            Tab("You", systemImage: "person.crop.circle.fill", value: 4) { YouView() }
        }
    }
}
