import Foundation

enum UnitSystem: String, Codable, CaseIterable, Identifiable {
    case metric, imperial
    var id: String { rawValue }
    var name: String { self == .metric ? "Metric (km)" : "Imperial (mi)" }
}

enum ZoneMethod: String, Codable, CaseIterable, Identifiable {
    case percentMax, heartRateReserve
    var id: String { rawValue }
    var name: String { self == .percentMax ? "% of Max HR" : "Heart Rate Reserve" }
}

struct ActivityAnnotation: Codable, Hashable {
    var title: String?
    var notes: String?
    var gearID: UUID?
    /// 1–10 perceived exertion.
    var perceivedExertion: Int?
    var tag: ActivityTag?
}

enum ActivityTag: String, Codable, CaseIterable, Identifiable {
    case race, longRun, workout, easy, commute
    var id: String { rawValue }
    var name: String {
        switch self {
        case .race: "Race"
        case .longRun: "Long Run"
        case .workout: "Workout"
        case .easy: "Easy"
        case .commute: "Commute"
        }
    }
    var symbol: String {
        switch self {
        case .race: "flag.checkered"
        case .longRun: "road.lanes"
        case .workout: "stopwatch"
        case .easy: "leaf"
        case .commute: "briefcase"
        }
    }
}

enum GearKind: String, Codable, CaseIterable, Identifiable {
    case shoes, bike
    var id: String { rawValue }
    var name: String { self == .shoes ? "Shoes" : "Bike" }
    var symbol: String { self == .shoes ? "shoeprints.fill" : "bicycle" }
}

struct Gear: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var brand: String = ""
    var kind: GearKind
    /// Meters already on the gear before tracking began.
    var startDistance: Double = 0
    /// Suggested retirement distance in meters.
    var retireDistance: Double
    var defaultSports: [Sport]
    var inUseSince: Date
    var isRetired = false
}

enum GoalMetric: String, Codable, CaseIterable, Identifiable {
    case distance, time, elevation, count
    var id: String { rawValue }
    var name: String {
        switch self {
        case .distance: "Distance"
        case .time: "Time"
        case .elevation: "Elevation"
        case .count: "Activities"
        }
    }
}

enum GoalPeriod: String, Codable, CaseIterable, Identifiable {
    case week, month, year
    var id: String { rawValue }
    var name: String {
        switch self {
        case .week: "Weekly"
        case .month: "Monthly"
        case .year: "Yearly"
        }
    }
    var component: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

struct Goal: Codable, Identifiable, Hashable {
    var id = UUID()
    /// nil = all sports.
    var sport: Sport?
    var metric: GoalMetric
    var period: GoalPeriod
    /// Meters, seconds, meters or count depending on metric.
    var target: Double
}

struct GeoPoint: Codable, Hashable {
    var lat: Double
    var lon: Double
}

struct Segment: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var sport: Sport
    var points: [GeoPoint]
    var distance: Double
    var elevationGain: Double
    var createdAt: Date
    var sourceActivityID: UUID?
}

/// Everything the user creates or configures. Persisted as JSON.
struct UserData: Codable {
    var athleteName = "Athlete"
    var units: UnitSystem = Locale.current.measurementSystem == .us ? .imperial : .metric
    var maxHR: Double?
    var restingHR: Double?
    var zoneMethod: ZoneMethod = .percentMax
    var useDemoData = false
    var hasOnboarded = false
    var notifyNewActivities = false
    var annotations: [UUID: ActivityAnnotation] = [:]
    var gear: [Gear] = []
    var goals: [Goal] = []
    var segments: [Segment] = []
    var plan: TrainingPlan?
    var ftp: Double?
    var merges: [ActivityMerge] = []
    /// Keep the plan's next 7 days on Apple Watch.
    var watchAutoSync = false
    /// Sunday-evening summary notification.
    var weeklySummary = true
    var iCloudBackup = true
    /// Last change to anything that's backed up, for iCloud conflict resolution.
    var modifiedAt: Date?

    init() {}

    // Tolerant decoding so future fields never wipe existing data.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = UserData()
        athleteName = (try? c.decodeIfPresent(String.self, forKey: .athleteName)) ?? d.athleteName
        units = (try? c.decodeIfPresent(UnitSystem.self, forKey: .units)) ?? d.units
        maxHR = try? c.decodeIfPresent(Double.self, forKey: .maxHR)
        restingHR = try? c.decodeIfPresent(Double.self, forKey: .restingHR)
        zoneMethod = (try? c.decodeIfPresent(ZoneMethod.self, forKey: .zoneMethod)) ?? d.zoneMethod
        useDemoData = (try? c.decodeIfPresent(Bool.self, forKey: .useDemoData)) ?? false
        hasOnboarded = (try? c.decodeIfPresent(Bool.self, forKey: .hasOnboarded)) ?? false
        notifyNewActivities = (try? c.decodeIfPresent(Bool.self, forKey: .notifyNewActivities)) ?? false
        annotations = (try? c.decodeIfPresent([UUID: ActivityAnnotation].self, forKey: .annotations)) ?? [:]
        gear = (try? c.decodeIfPresent([Gear].self, forKey: .gear)) ?? []
        goals = (try? c.decodeIfPresent([Goal].self, forKey: .goals)) ?? []
        segments = (try? c.decodeIfPresent([Segment].self, forKey: .segments)) ?? []
        plan = try? c.decodeIfPresent(TrainingPlan.self, forKey: .plan)
        ftp = try? c.decodeIfPresent(Double.self, forKey: .ftp)
        merges = (try? c.decodeIfPresent([ActivityMerge].self, forKey: .merges)) ?? []
        watchAutoSync = (try? c.decodeIfPresent(Bool.self, forKey: .watchAutoSync)) ?? false
        weeklySummary = (try? c.decodeIfPresent(Bool.self, forKey: .weeklySummary)) ?? true
        iCloudBackup = (try? c.decodeIfPresent(Bool.self, forKey: .iCloudBackup)) ?? true
        modifiedAt = try? c.decodeIfPresent(Date.self, forKey: .modifiedAt)
    }
}
