import SwiftUI
import UserNotifications

@main
struct PaceApp: App {
    @State private var model: AppModel
    private let notificationRouter = NotificationRouter()

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        notificationRouter.onOpen = { id in model.openActivity(id) }
        UNUserNotificationCenter.current().delegate = notificationRouter
        // Register the Health observer at launch so background deliveries are handled.
        BackgroundSync.start(model: model)
    }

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
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-widgetGallery") {
                WidgetGallery()
            } else if model.user.hasOnboarded {
                MainTabView()
            } else {
                OnboardingView()
            }
            #else
            if model.user.hasOnboarded {
                MainTabView()
            } else {
                OnboardingView()
            }
            #endif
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
                BackgroundSync.start(model: model)
                Task { await model.refresh() }
            }
        }
        .onOpenURL { model.handle(url: $0) }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = MainTabView.initialTab

    static var initialTab: Int {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        return 0
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Activities", systemImage: "house", value: 0) { HomeView() }
            Tab("Training", systemImage: "chart.line.uptrend.xyaxis", value: 1) { TrainingView() }
            Tab("Maps", systemImage: "map", value: 2) { MapsView() }
            Tab("Records", systemImage: "trophy", value: 3) { RecordsView() }
            Tab("You", systemImage: "person.crop.circle", value: 4) { YouView() }
        }
        .minimizingTabBar()
        .onChange(of: model.pendingTab, initial: true) { _, t in
            if let t { tab = t; model.pendingTab = nil }
        }
    }
}

extension View {
    /// iOS 26: the floating tab bar shrinks while scrolling long content.
    @ViewBuilder func minimizingTabBar() -> some View {
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}
