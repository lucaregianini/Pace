import Foundation
import HealthKit
import UserNotifications
import AppIntents

/// Wakes the app when Apple Health saves a new workout so analysis, widgets and notifications stay current.
@MainActor
enum BackgroundSync {
    private static let store = HKHealthStore()
    private static var started = false

    static func start(model: AppModel) {
        guard !started, HKHealthStore.isHealthDataAvailable(), model.user.hasOnboarded, !model.user.useDemoData else { return }
        started = true
        let type = HKObjectType.workoutType()
        let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
            guard error == nil else { completion(); return }
            Task { @MainActor in
                await model.handleHealthUpdate()
                completion()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
    }
}

@MainActor
enum Notifier {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func announce(_ a: ActivitySummary, model: AppModel) async {
        let fmt = Fmt(units: model.user.units)
        let prs = Efforts.definitions(for: a.sport).filter { model.insights.bestEfforts[$0.id]?.first?.activityID == a.id }
        let content = UNMutableNotificationContent()
        var parts: [String] = []
        if a.hasDistance {
            let ps = fmt.paceOrSpeed(a.avgSpeed, sport: a.sport)
            parts.append(fmt.distanceWithUnit(a.distance))
            parts.append("\(ps.0) \(ps.1)")
        }
        parts.append(fmt.duration(a.movingTime))
        if let e = model.insights.effort[a.id] { parts.append("Relative Effort \(Int(e))") }

        if let top = prs.last, let secs = model.analyses[a.id]?.bestEfforts[top.id] {
            content.title = "New \(top.name) PR 🏆"
            content.body = "\(fmt.duration(secs)) during \(model.title(for: a))." + (prs.count > 1 ? " Plus \(prs.count - 1) more personal record\(prs.count > 2 ? "s" : "")." : "")
        } else {
            content.title = "\(model.title(for: a)) analyzed"
            content.body = parts.joined(separator: " · ")
        }
        content.sound = .default
        content.userInfo = ["activityID": a.id.uuidString]
        let request = UNNotificationRequest(identifier: a.id.uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// Routes notification taps to the activity and shows banners while the app is open.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: (@MainActor (UUID) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let s = response.notification.request.content.userInfo["activityID"] as? String, let id = UUID(uuidString: s) else { return }
        await MainActor.run { onOpen?(id) }
    }
}

struct PaceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WeekSummaryIntent(),
                    phrases: ["How's my training week in \(.applicationName)",
                              "Weekly summary in \(.applicationName)",
                              "How much did I train this week in \(.applicationName)"],
                    shortTitle: "This Week", systemImageName: "calendar")
        AppShortcut(intent: LastActivityIntent(),
                    phrases: ["How was my last workout in \(.applicationName)",
                              "Last run in \(.applicationName)"],
                    shortTitle: "Last Workout", systemImageName: "figure.run")
        AppShortcut(intent: TrainingStatusIntent(),
                    phrases: ["What's my training status in \(.applicationName)",
                              "Am I fresh in \(.applicationName)"],
                    shortTitle: "Training Status", systemImageName: "chart.line.uptrend.xyaxis")
    }
}
