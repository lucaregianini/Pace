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

    static let weeklyID = "weekly-summary"

    /// Schedules (or refreshes) the Sunday 7 pm summary with the week's numbers so far. Re-run after every sync.
    @MainActor
    static func scheduleWeeklySummary(_ model: AppModel) {
        let center = UNUserNotificationCenter.current()
        guard model.user.weeklySummary, model.user.hasOnboarded else {
            center.removePendingNotificationRequests(withIdentifiers: [weeklyID])
            return
        }
        guard let review = Coach.weekReview(model) else { return }
        let fmt = Fmt(units: model.user.units)
        let cal = Calendar.current
        var comps = DateComponents()
        comps.weekday = 1
        comps.hour = 19
        guard let fire = cal.nextDate(after: Date(), matching: comps, matchingPolicy: .nextTime),
              fire < review.end.addingTimeInterval(86400) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your week in Pace"
        var parts: [String] = []
        let runs = review.activities.filter { $0.sport == .run }.count
        if review.runDistance > 0 { parts.append("\(fmt.distanceWithUnit(review.runDistance, decimals: 1)) over \(runs) run\(runs == 1 ? "" : "s")") }
        else if !review.activities.isEmpty { parts.append("\(review.activities.count) workout\(review.activities.count == 1 ? "" : "s")") }
        if review.time > 0 { parts.append(fmt.durationShort(review.time)) }
        if !review.prs.isEmpty { parts.append("\(review.prs.count) PR\(review.prs.count == 1 ? "" : "s") 🏆") }
        content.body = (parts.isEmpty ? "" : parts.joined(separator: " · ") + ". ") + review.headline
        content.sound = .default
        content.userInfo = ["route": "weekly"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            try? await center.add(UNNotificationRequest(identifier: weeklyID, content: content, trigger: trigger))
        }
    }
}

/// Routes notification taps to the activity and shows banners while the app is open.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: (@MainActor (UUID) -> Void)?
    var onRoute: (@MainActor (String) -> Void)?

    // Completion-handler versions, finished on the main thread: with the async versions iOS completed the tap
    // on a background thread and UIKit aborted the app (crash when opening a workout from a notification).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async { completionHandler([.banner, .sound]) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let route = info["route"] as? String
        let id = (info["activityID"] as? String).flatMap(UUID.init(uuidString:))
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                if let route { onRoute?(route) } else if let id { onOpen?(id) }
            }
            completionHandler()
        }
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
