import Foundation

/// Pre-formatted training summary the app writes to the shared App Group for widgets, Siri and controls.
struct WidgetSnapshot: Codable, Equatable {
    struct Goal: Codable, Equatable {
        var label: String
        var progress: Double
        var valueText: String
        var targetText: String
    }

    struct LastActivity: Codable, Equatable {
        var id: UUID
        var title: String
        var sportName: String
        var sportSymbol: String
        var date: Date
        var primaryText: String
        var secondaryText: String
        var timeText: String
        var effort: Double?
        /// Normalized 0…1 route points (x, y), y down.
        var route: [[Double]]
    }

    var generated: Date
    var distanceUnit: String
    var weekDistanceValue: String
    var weekTimeText: String
    var weekElevationText: String
    var weekCount: Int
    var weekEffort: Double
    /// Training minutes per day for the current week (7 entries, first day of week first).
    var dailyMinutes: [Double]
    var dayLetters: [String]
    var todayIndex: Int
    var goal: Goal?
    var statusTitle: String
    var statusSymbol: String
    var statusMessage: String
    var fitness: Double?
    var fatigue: Double?
    var form: Double?
    var streakWeeks: Int
    var yearDistanceText: String
    var last: LastActivity?

    static let appGroup = "group.com.lucar.Pace"
    static let deepLinkScheme = "pace"

    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-snapshot.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns true when the stored snapshot changed.
    @discardableResult
    func save() -> Bool {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return false }
        if var old = Self.load() {
            old.generated = generated
            if old == self { return false }
        }
        try? data.write(to: url, options: .atomic)
        return true
    }

    var weekSummarySentence: String {
        weekCount == 0
            ? "No workouts yet this week."
            : "This week: \(weekDistanceValue) \(distanceUnit) in \(weekTimeText) across \(weekCount) workout\(weekCount == 1 ? "" : "s")."
    }

    static let placeholder = WidgetSnapshot(
        generated: Date(), distanceUnit: "km", weekDistanceValue: "32.4", weekTimeText: "3h 05m", weekElevationText: "412 m",
        weekCount: 4, weekEffort: 260, dailyMinutes: [45, 0, 52, 38, 0, 70, 0], dayLetters: ["M", "T", "W", "T", "F", "S", "S"],
        todayIndex: 5, goal: Goal(label: "Weekly Run Distance", progress: 0.72, valueText: "32.4 km", targetText: "45 km"),
        statusTitle: "Productive", statusSymbol: "arrow.up.right", statusMessage: "You're building fitness.",
        fitness: 58, fatigue: 71, form: -13, streakWeeks: 9, yearDistanceText: "1,284 km",
        last: LastActivity(id: UUID(), title: "Morning Run", sportName: "Run", sportSymbol: "figure.run", date: Date(),
                           primaryText: "10.02 km", secondaryText: "4:58 /km", timeText: "49:47", effort: 92,
                           route: (0...40).map { i in
                               let a = Double(i) / 40 * 2 * .pi
                               return [0.5 + 0.4 * cos(a) * (1 + 0.2 * sin(3 * a)), 0.5 + 0.35 * sin(a)]
                           })
    )
}
