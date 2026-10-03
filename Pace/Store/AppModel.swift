import SwiftUI
import Observation

struct Totals {
    var count = 0
    var distance = 0.0
    var time = 0.0
    var elevation = 0.0
    var energy = 0.0

    mutating func add(_ a: ActivitySummary, elevation e: Double?) {
        count += 1
        distance += a.distance
        time += a.movingTime
        elevation += e ?? 0
        energy += a.energy ?? 0
    }

    func value(_ metric: GoalMetric) -> Double {
        switch metric {
        case .distance: distance
        case .time: time
        case .elevation: elevation
        case .count: Double(count)
        }
    }
}

@Observable
@MainActor
final class AppModel {
    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    var user: UserData {
        didSet {
            // Stamping modifiedAt re-enters this observer (the @Observable macro turns `user` into a computed
            // property); the flag stops it recursing forever.
            guard !stampingModified else { return }
            if !applyingCloud {
                stampingModified = true
                user.modifiedAt = Date()
                stampingModified = false
                CloudBackup.backup(user)
            }
            Persistence.save(user, to: "user.json")
            if oldValue.maxHR != user.maxHR || oldValue.restingHR != user.restingHR || oldValue.zoneMethod != user.zoneMethod {
                refreshInsights()
            }
            if oldValue.segments != user.segments { segmentCache = [:] }
        }
    }

    private(set) var activities: [ActivitySummary] = []
    /// Workouts exactly as stored in Apple Health (before user merges are applied).
    private(set) var rawActivities: [ActivitySummary] = []
    private(set) var analyses: [UUID: ActivityAnalysis] = [:]
    private(set) var trends = HealthTrends()
    private(set) var insights = Insights()
    private(set) var phase: Phase = .idle
    private(set) var analysisProgress: Double?
    private(set) var analysisRemaining = 0
    /// Set from the weekly notification; the Training tab presents the review.
    var showWeeklyReview = false

    private var source: any ActivityDataSource
    private var detailCache: [UUID: ActivityDetail] = [:]
    private var detailOrder: [UUID] = []
    private var analysisTask: Task<Void, Never>?
    private var analysisRunning = false
    private var needsAnotherPass = false
    private var lastRefresh: Date?
    private var requestedAuthThisLaunch = false
    @ObservationIgnored private var analysisGeneration = 0
    /// Workouts a "Re-analyze" asked for; their old results stay visible until the new ones replace them.
    @ObservationIgnored private var reanalyzeIDs: Set<UUID> = []
    /// Workouts that couldn't be read recently (locked, route not synced yet, timed out): not retried for a while.
    @ObservationIgnored private var retryAfter: [UUID: Date] = [:]
    @ObservationIgnored private var applyingCloud = false
    @ObservationIgnored private var stampingModified = false
    @ObservationIgnored private var segmentCache: [UUID: [SegmentEffort]] = [:]
    @ObservationIgnored private var heatmapCache: [String: [[CLLocationCoordinate2DWrapper]]] = [:]

    init() {
        var u = Persistence.load(UserData.self, from: "user.json") ?? UserData()
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo") { u.useDemoData = true; u.hasOnboarded = true }
        #if targetEnvironment(simulator)
        if u.hasOnboarded && !u.useDemoData && !HealthKitSource.isAvailable { u.useDemoData = true }
        #endif
        user = u
        source = u.useDemoData ? DemoSource() : HealthKitSource()
        loadCaches()
    }

    /// Adopts a newer backup from iCloud (another device, or a reinstall). Device-specific choices stay local.
    func applyCloudBackup(_ cloud: UserData) {
        var u = cloud
        u.useDemoData = user.useDemoData
        u.hasOnboarded = user.hasOnboarded || cloud.hasOnboarded
        applyingCloud = true
        user = u
        applyingCloud = false
        segmentCache = [:]
        rebuildActivities()
    }

    private var suffix: String { user.useDemoData ? "demo" : "health" }

    private func loadCaches() {
        rawActivities = Persistence.load([ActivitySummary].self, from: "summaries-\(suffix).json") ?? []
        activities = MergeEngine.apply(rawActivities, merges: user.merges)
        let list = Persistence.load([ActivityAnalysis].self, from: "analyses-\(suffix).json") ?? []
        analyses = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        trends = Persistence.load(HealthTrends.self, from: "trends-\(suffix).json") ?? HealthTrends()
        refreshInsights()
    }

    private func saveAnalyses() {
        let valid = Set(activities.map(\.id)).union(rawActivities.map(\.id))
        let list = analyses.values.filter { valid.contains($0.id) }
        Persistence.saveInBackground(Array(list), to: "analyses-\(suffix).json")
    }

    // MARK: Loading

    func connectHealth() async {
        do {
            try await HealthKitSource().requestAuthorization()
        } catch {
            phase = .failed(error.localizedDescription)
        }
        if user.useDemoData { switchSource(demo: false) }
        user.hasOnboarded = true
        await refresh(force: true)
    }

    func startDemo() async {
        switchSource(demo: true)
        user.hasOnboarded = true
        await refresh(force: true)
    }

    func switchSource(demo: Bool) {
        guard demo != user.useDemoData || activities.isEmpty else { return }
        analysisTask?.cancel()
        analysisTask = nil
        analysisRunning = false
        analysisProgress = nil
        user.useDemoData = demo
        source = demo ? DemoSource() : HealthKitSource()
        detailCache = [:]
        detailOrder = []
        segmentCache = [:]
        heatmapCache = [:]
        lastRefresh = nil
        loadCaches()
    }

    func refresh(force: Bool = false) async {
        guard phase != .loading else { return }
        if !user.useDemoData, user.hasOnboarded, !requestedAuthThisLaunch {
            requestedAuthThisLaunch = true
            try? await source.requestAuthorization()
        }
        if !force, let last = lastRefresh, Date().timeIntervalSince(last) < 120 { startAnalysis(); return }
        phase = .loading
        do {
            let list = try await source.loadSummaries()
            rawActivities = list
            activities = MergeEngine.apply(list, merges: user.merges)
            Persistence.saveInBackground(list, to: "summaries-\(suffix).json")
            phase = .loaded
            lastRefresh = Date()
        } catch {
            phase = .failed(error.localizedDescription)
        }
        trends = await source.loadTrends()
        Persistence.saveInBackground(trends, to: "trends-\(suffix).json")
        heatmapCache = [:]
        refreshInsights()
        adaptPlan()
        Notifier.scheduleWeeklySummary(self)
        startAnalysis()
    }

    /// Starts analyzing pending workouts. Never interrupts a pass that's already running:
    /// new work is picked up by another pass when the current one finishes.
    func startAnalysis(restart: Bool = false) {
        if restart {
            analysisTask?.cancel()
            analysisTask = nil
            analysisRunning = false
        }
        if analysisRunning {
            needsAnotherPass = true
            return
        }
        analysisRunning = true
        analysisGeneration += 1
        let generation = analysisGeneration
        analysisTask = Task {
            repeat {
                needsAnotherPass = false
                await runAnalysis()
            } while needsAnotherPass && !Task.isCancelled
            // A pass cancelled by a restart must not clear the state of the pass that replaced it.
            guard generation == analysisGeneration else { return }
            analysisRunning = false
            analysisProgress = nil
            adaptPlan()
        }
    }

    /// Waits (bounded) for the current analysis pass to finish.
    func waitForAnalysis(timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while analysisRunning, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    func reanalyzeAll() {
        reanalyzeIDs = Set(activities.map(\.id))
        segmentCache = [:]
        heatmapCache = [:]
        startAnalysis(restart: true)
    }

    private func runAnalysis() async {
        // Newest first so recent activities light up quickly.
        // Only workouts that are new or whose cached analysis is outdated for their kind.
        let now = Date()
        let pending = activities.filter { a in
            if let t = retryAfter[a.id], t > now { return false }
            return reanalyzeIDs.contains(a.id) || (analyses[a.id].map { !$0.isCurrent(for: a) } ?? true)
        }
        guard !pending.isEmpty else { analysisProgress = nil; return }
        analysisRemaining = pending.count
        analysisProgress = 0
        let source = self.source
        var partsMap: [UUID: [ActivitySummary]] = [:]
        for s in pending { if let p = mergeParts(for: s.id) { partsMap[s.id] = p } }
        var queue = pending.makeIterator()
        var done = 0
        // Several workouts in parallel: Health queries and math overlap, ~3–4× faster than one at a time.
        await withTaskGroup(of: (UUID, ActivityAnalysis?).self) { group in
            for _ in 0..<3 {
                if let s = queue.next() { group.addTask { (s.id, await Self.analyzeWithTimeout(s, parts: partsMap[s.id], source: source)) } }
            }
            for await (id, result) in group {
                if Task.isCancelled { break }
                // A timed-out workout is skipped for now and retried on a later pass.
                // nil means it couldn't be read (iPhone locked, or too slow): keep the old result, retry next pass.
                if let result { analyses[id] = result; reanalyzeIDs.remove(id); retryAfter[id] = nil }
                else { retryAfter[id] = Date().addingTimeInterval(10 * 60) }
                done += 1
                analysisRemaining = pending.count - done
                analysisProgress = Double(done) / Double(pending.count)
                if done % 10 == 0 {
                    saveAnalyses()
                    refreshInsights()
                }
                if let s = queue.next() { group.addTask { (s.id, await Self.analyzeWithTimeout(s, parts: partsMap[s.id], source: source)) } }
            }
        }
        if Task.isCancelled { return }
        saveAnalyses()
        segmentCache = [:]
        heatmapCache = [:]
        refreshInsights()
    }

    /// Runs one analysis but gives up after `seconds` so a stuck Health query can't block the queue.
    /// Returns nil when the workout couldn't be read, so it's retried instead of saved without data.
    nonisolated private static func analyzeWithTimeout(_ s: ActivitySummary, parts: [ActivitySummary]?,
                                                       source: any ActivityDataSource, seconds: Double = 90) async -> ActivityAnalysis? {
        let once = ResumeOnce()
        let box = ContinuationBox<ActivityAnalysis?>()
        let work = Task.detached(priority: .utility) { await analyzeOne(s, parts: parts, source: source) }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<ActivityAnalysis?, Never>) in
                box.set(cont)
                Task.detached {
                    let r = await work.value
                    if once.claim() { box.resume(r) }
                }
                Task.detached {
                    try? await Task.sleep(for: .seconds(seconds))
                    if once.claim() { work.cancel(); box.resume(nil) }
                }
            }
        } onCancel: {
            work.cancel()
            if once.claim() { box.resume(nil) }
        }
    }

    nonisolated private static func analyzeOne(_ s: ActivitySummary, parts: [ActivitySummary]?, source: any ActivityDataSource) async -> ActivityAnalysis? {
        do {
            let detail = try await loadDetail(s, parts: parts, source: source, full: false)
            if Task.isCancelled { return nil }
            // The Watch saves a workout first and its GPS route a little later. Analyzing a just-finished outdoor
            // workout before the route arrives would save it without a map, so wait for it (up to 6 hours).
            let gpsExpected = s.sport.tracksDistance && !s.isIndoor && s.distance > 300
            if gpsExpected, detail.route.count < 2, s.end > Date().addingTimeInterval(-6 * 3600) { return nil }
            return Analyzer.analyze(id: s.id, sport: s.sport, summaryElevation: s.elevationGain, detail: detail)
        } catch SourceError.notFound {
            return ActivityAnalysis(id: s.id) // deleted from Health: nothing to analyze
        } catch {
            return nil
        }
    }

    /// Loads a workout's samples; merged activities are stitched together from their parts.
    nonisolated private static func loadDetail(_ s: ActivitySummary, parts: [ActivitySummary]?, source: any ActivityDataSource, full: Bool) async throws -> ActivityDetail {
        guard let parts, parts.count > 1 else { return try await source.loadDetail(for: s, full: full) }
        var loaded: [(ActivitySummary, ActivityDetail)] = []
        for p in parts {
            do { loaded.append((p, try await source.loadDetail(for: p, full: full))) }
            catch SourceError.notFound { continue }
        }
        guard !loaded.isEmpty else { throw SourceError.notFound }
        return MergeEngine.combine(loaded, start: s.start)
    }

    /// Re-applies merges after they change.
    func rebuildActivities() {
        activities = MergeEngine.apply(rawActivities, merges: user.merges)
        segmentCache = [:]
        heatmapCache = [:]
        refreshInsights()
    }

    func detail(for s: ActivitySummary) async -> ActivityDetail? {
        if let d = detailCache[s.id] { return d }
        guard let d = try? await Self.loadDetail(s, parts: mergeParts(for: s.id), source: source, full: true) else { return nil }
        detailCache[s.id] = d
        detailOrder.append(s.id)
        if detailOrder.count > 8 { detailCache[detailOrder.removeFirst()] = nil }
        if analyses[s.id] == nil {
            analyses[s.id] = Analyzer.analyze(id: s.id, sport: s.sport, summaryElevation: s.elevationGain, detail: d)
        }
        return d
    }

    func refreshInsights() {
        insights = Insights.compute(activities: activities, analyses: analyses, zones: zones)
        if !user.useDemoData || ProcessInfo.processInfo.arguments.contains("-demo") { syncWidgets() }
    }

    // MARK: Deep links & background updates

    /// Set by widgets, notifications and URLs; consumed by the Home tab.
    var pendingActivityID: UUID?
    var pendingTab: Int?

    func openActivity(_ id: UUID) {
        pendingTab = 0
        pendingActivityID = id
    }

    func handle(url: URL) {
        guard url.scheme == WidgetSnapshot.deepLinkScheme else { return }
        switch url.host {
        case "activity": if let id = UUID(uuidString: url.lastPathComponent) { openActivity(id) }
        case "training": pendingTab = 1
        case "weekly": pendingTab = 1; showWeeklyReview = true
        case "records": pendingTab = 3
        default: pendingTab = 0
        }
    }

    /// Called when Apple Health reports new workouts (also in the background).
    func handleHealthUpdate() async {
        guard user.hasOnboarded, !user.useDemoData else { return }
        let known = Set(activities.map(\.id))
        await refresh(force: true)
        // Background time is limited: wait briefly for new workouts (analyzed first), never indefinitely.
        await waitForAnalysis(timeout: 20)
        guard !known.isEmpty, user.notifyNewActivities else { return }
        let fresh = activities.filter { !known.contains($0.id) && $0.end > Date().addingTimeInterval(-36 * 3600) }
        for a in fresh.prefix(3) { await Notifier.announce(a, model: self) }
    }

    // MARK: Heart rate settings

    var ageBasedMaxHR: Double? {
        guard let b = trends.birthDate else { return nil }
        let age = Calendar.current.dateComponents([.year], from: b, to: Date()).year ?? 0
        return age > 5 ? 208 - 0.7 * Double(age) : nil
    }

    var maxHR: Double {
        if let m = user.maxHR { return m }
        if let o = insights.observedMaxHR, o >= 160 { return o.rounded() }
        return (ageBasedMaxHR ?? 190).rounded()
    }

    var restingHR: Double {
        if let r = user.restingHR { return r }
        let recent = trends.restingHR.suffix(30)
        return recent.isEmpty ? 60 : (recent.reduce(0) { $0 + $1.value } / Double(recent.count)).rounded()
    }

    var zones: HRZones { HRZones(max: maxHR, rest: restingHR, method: user.zoneMethod) }

    // MARK: Activity helpers

    func activity(_ id: UUID) -> ActivitySummary? { activities.first { $0.id == id } }

    func title(for a: ActivitySummary) -> String {
        if let t = user.annotations[a.id]?.title, !t.isEmpty { return t }
        return a.defaultTitle
    }

    func elevation(for a: ActivitySummary) -> Double? { a.elevationGain ?? analyses[a.id]?.elevationGain }

    func zoneSeconds(for id: UUID) -> [Double]? {
        guard let h = analyses[id]?.hrHistogram, !h.isEmpty else { return nil }
        return zones.seconds(histogram: h)
    }

    var availableSports: [Sport] {
        var counts: [Sport: Int] = [:]
        for a in activities { counts[a.sport, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.map(\.key)
    }

    var primarySport: Sport { availableSports.first ?? .run }

    func totals(sport: Sport?, from: Date, to: Date) -> Totals {
        var t = Totals()
        for a in activities where a.start >= from && a.start < to && (sport == nil || a.sport == sport) {
            t.add(a, elevation: elevation(for: a))
        }
        return t
    }

    // MARK: Annotations, gear, goals

    func annotation(for id: UUID) -> ActivityAnnotation { user.annotations[id] ?? ActivityAnnotation() }

    func setAnnotation(_ a: ActivityAnnotation, for id: UUID) { user.annotations[id] = a }

    func gear(for a: ActivitySummary) -> Gear? {
        if let gid = user.annotations[a.id]?.gearID { return user.gear.first { $0.id == gid } }
        return user.gear.first { !$0.isRetired && $0.defaultSports.contains(a.sport) && a.start >= $0.inUseSince }
    }

    func distance(of gear: Gear) -> Double {
        gear.startDistance + activities.filter { self.gear(for: $0)?.id == gear.id }.reduce(0) { $0 + $1.distance }
    }

    func activities(using gear: Gear) -> [ActivitySummary] {
        activities.filter { self.gear(for: $0)?.id == gear.id }
    }

    func progress(for goal: Goal) -> Double {
        guard let interval = Calendar.current.dateInterval(of: goal.period.component, for: Date()) else { return 0 }
        return totals(sport: goal.sport, from: interval.start, to: interval.end).value(goal.metric)
    }

    // MARK: Segments

    func addSegment(_ s: Segment) { user.segments.append(s) }

    func deleteSegment(_ id: UUID) { user.segments.removeAll { $0.id == id } }

    func efforts(for segment: Segment) -> [SegmentEffort] {
        if let cached = segmentCache[segment.id] { return cached }
        let segTrack = SegmentMatcher.track(for: segment)
        var out: [SegmentEffort] = []
        for a in activities where a.sport == segment.sport {
            guard let track = analyses[a.id]?.track, track.count > 1 else { continue }
            for (s, e) in SegmentMatcher.matches(segment: segment, segmentTrack: segTrack, activityTrack: track) {
                out.append(SegmentEffort(segmentID: segment.id, activityID: a.id, date: a.start.addingTimeInterval(s),
                                         elapsed: e - s, startT: s))
            }
        }
        out.sort { $0.elapsed < $1.elapsed }
        segmentCache[segment.id] = out
        return out
    }

    func segmentEfforts(in activityID: UUID) -> [(Segment, SegmentEffort, Int)] {
        user.segments.flatMap { seg -> [(Segment, SegmentEffort, Int)] in
            let all = efforts(for: seg)
            return all.enumerated().compactMap { idx, e in e.activityID == activityID ? (seg, e, idx + 1) : nil }
        }
    }

    // MARK: Heatmap

    func heatmapLines(sport: Sport?, year: Int?) -> [[CLLocationCoordinate2DWrapper]] {
        let key = "\(sport?.rawValue ?? "all")-\(year ?? 0)"
        if let c = heatmapCache[key] { return c }
        let cal = Calendar.current
        let lines = activities.compactMap { a -> [CLLocationCoordinate2DWrapper]? in
            guard sport == nil || a.sport == sport else { return nil }
            if let year, cal.component(.year, from: a.start) != year { return nil }
            guard let track = analyses[a.id]?.track, track.count > 1 else { return nil }
            let simple = Geo.simplify(track, epsilon: 15, lat: \.lat, lon: \.lon)
            return simple.map { CLLocationCoordinate2DWrapper(lat: $0.lat, lon: $0.lon) }
        }
        heatmapCache[key] = lines
        return lines
    }
}

struct CLLocationCoordinate2DWrapper: Hashable {
    let lat: Double
    let lon: Double
}

/// Thread-safe one-shot flag for racing a result against a timeout.
final class ContinuationBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T, Never>?
    private var pending: T?
    private var hasPending = false
    func set(_ c: CheckedContinuation<T, Never>) {
        lock.lock(); defer { lock.unlock() }
        if hasPending { c.resume(returning: pending!) } else { cont = c }
    }
    func resume(_ value: T) {
        lock.lock(); defer { lock.unlock() }
        if let c = cont { cont = nil; c.resume(returning: value) } else { pending = value; hasPending = true }
    }
}

final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
