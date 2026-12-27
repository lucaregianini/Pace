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
        notificationRouter.onRoute = { route in model.handle(url: URL(string: "pace://\(route)")!) }
        UNUserNotificationCenter.current().delegate = notificationRouter
        // Register the Health observer at launch so background deliveries are handled.
        BackgroundSync.start(model: model)
        CloudBackup.start(model)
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
                // Also resumes analysis that stopped while the app was in the background or the phone was locked.
                Task { await model.refresh() }
            }
        }
        .onOpenURL { model.handle(url: $0) }
    }
}

/// Shrinks the tab bar while scrolling and floats today's run above it on the Activities tab.
private struct GlassTabBar: ViewModifier {
    let showsToday: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory(isEnabled: showsToday) { TodayRunButton(inAccessory: true) }
        } else if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = MainTabView.initialTab
    @State private var homeAtRoot = true

    static var initialTab: Int {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        return 0
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Activities", systemImage: "house", value: 0) { HomeView(isAtRoot: $homeAtRoot) }
            Tab("Training", systemImage: "chart.line.uptrend.xyaxis", value: 1) { TrainingView() }
            Tab("Maps", systemImage: "map", value: 2) { MapsView() }
            Tab("Records", systemImage: "trophy", value: 3) { RecordsView() }
            Tab("You", systemImage: "person.crop.circle", value: 4) { YouView() }
        }
        .modifier(GlassTabBar(showsToday: tab == 0 && homeAtRoot))
        .onChange(of: model.pendingTab, initial: true) { _, t in
            if let t { tab = t; model.pendingTab = nil }
        }
    }
}

