import Foundation
import HealthKit
import CoreLocation

/// Reads workouts and their samples from Apple Health. Read-only.
actor HealthKitSource: ActivityDataSource {
    private let store = HKHealthStore()
    private var workouts: [UUID: HKWorkout] = [:]

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    private static let quantityIDs: [HKQuantityTypeIdentifier] = [
        .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .vo2Max, .bodyMass,
        .distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceDownhillSnowSports,
        .activeEnergyBurned, .stepCount, .flightsClimbed,
        .runningPower, .runningSpeed, .runningStrideLength, .runningVerticalOscillation, .runningGroundContactTime,
        .cyclingPower, .cyclingCadence, .cyclingSpeed,
    ]

    func requestAuthorization() async throws {
        guard Self.isAvailable else { throw SourceError.unavailable }
        var read: Set<HKObjectType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        if let dob = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) { read.insert(dob) }
        for id in Self.quantityIDs { read.insert(HKQuantityType(id)) }
        read.insert(HKCategoryType(.sleepAnalysis))
        try await store.requestAuthorization(toShare: [], read: read)
    }

    // MARK: Summaries

    func loadSummaries() async throws -> [ActivitySummary] {
        guard Self.isAvailable else { throw SourceError.unavailable }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout()],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let results = try await descriptor.result(for: store)
        var out: [ActivitySummary] = []
        out.reserveCapacity(results.count)
        for w in results where w.duration >= 60 {
            workouts[w.uuid] = w
            out.append(Self.summary(from: w))
        }
        return out
    }

    static func summary(from w: HKWorkout) -> ActivitySummary {
        let meta = w.metadata ?? [:]
        let sport = Sport(w.workoutActivityType)

        var distance = 0.0
        for id in [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceDownhillSnowSports] {
            if let q = w.statistics(for: HKQuantityType(id))?.sumQuantity() {
                distance = q.doubleValue(for: .meter())
                break
            }
        }

        if distance == 0, let total = w.totalDistance {
            distance = total.doubleValue(for: .meter())
        }

        let hr = w.statistics(for: HKQuantityType(.heartRate))
        let energy = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        let powerStats = w.statistics(for: HKQuantityType(.runningPower)) ?? w.statistics(for: HKQuantityType(.cyclingPower))

        var cadence: Double?
        if let c = w.statistics(for: HKQuantityType(.cyclingCadence))?.averageQuantity() {
            cadence = c.doubleValue(for: bpm)
        } else if sport.usesPace, let steps = w.statistics(for: HKQuantityType(.stepCount))?.sumQuantity(), w.duration > 0 {
            cadence = steps.doubleValue(for: .count()) / (w.duration / 60)
        }

        let indoor = (meta[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue ?? false
        let elevation = (meta[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
        let temp = (meta[HKMetadataKeyWeatherTemperature] as? HKQuantity)?.doubleValue(for: .degreeCelsius())
        // Watch stores humidity in "percent" units already (e.g. 63), but tolerate 0–1 fractions too.
        let humidity = (meta[HKMetadataKeyWeatherHumidity] as? HKQuantity).map { q -> Double in
            let v = q.doubleValue(for: .percent())
            return v <= 1 ? v * 100 : v
        }

        return ActivitySummary(
            id: w.uuid, sport: sport, isIndoor: indoor,
            start: w.startDate, end: w.endDate, movingTime: w.duration,
            distance: distance, energy: energy, elevationGain: elevation,
            avgHR: hr?.averageQuantity()?.doubleValue(for: bpm),
            maxHR: hr?.maximumQuantity()?.doubleValue(for: bpm),
            avgPower: powerStats?.averageQuantity()?.doubleValue(for: .watt()),
            avgCadence: cadence, temperature: temp, humidity: humidity,
            sourceName: w.sourceRevision.source.name
        )
    }

    // MARK: Detail

    private func workout(id: UUID) async throws -> HKWorkout {
        if let w = workouts[id] { return w }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObject(with: id))],
            sortDescriptors: []
        )
        guard let w = try await descriptor.result(for: store).first else { throw SourceError.notFound }
        workouts[id] = w
        return w
    }

    func loadDetail(for summary: ActivitySummary, full: Bool) async throws -> ActivityDetail {
        let w = try await workout(id: summary.id)
        let start = w.startDate, end = w.endDate
        let sport = summary.sport
        let store = self.store

        let distID: HKQuantityTypeIdentifier? = switch sport {
        case .run, .walk, .hike: .distanceWalkingRunning
        case .ride: .distanceCycling
        case .swim: .distanceSwimming
        case .ski: .distanceDownhillSnowSports
        default: nil
        }
        let powerID: HKQuantityTypeIdentifier? = sport == .ride ? .cyclingPower : sport.usesPace ? .runningPower : nil

        async let route = Self.route(for: w, store: store)
        async let hr = Self.series(.heartRate, unit: Self.bpm, cumulative: false, interval: 5, start: start, end: end, store: store)
        async let dist: [TimedValue] = try distID == nil ? [] :
            Self.series(distID!, unit: .meter(), cumulative: true, interval: 3, start: start, end: end, store: store)
        async let power: [TimedValue] = try powerID == nil ? [] :
            Self.series(powerID!, unit: .watt(), cumulative: false, interval: 5, start: start, end: end, store: store)

        var d = ActivityDetail()
        d.route = try await route
        d.heartRate = try await hr
        d.distance = Self.cumulative(try await dist)
        d.power = try await power

        if full {
            if sport == .ride {
                d.cadence = try await Self.series(.cyclingCadence, unit: Self.bpm, cumulative: false, interval: 5, start: start, end: end, store: store)
            } else if sport.usesPace {
                async let steps = Self.series(.stepCount, unit: .count(), cumulative: true, interval: 10, start: start, end: end, store: store)
                async let stride = Self.series(.runningStrideLength, unit: .meter(), cumulative: false, interval: 10, start: start, end: end, store: store)
                async let vo = Self.series(.runningVerticalOscillation, unit: .meterUnit(with: .centi), cumulative: false, interval: 10, start: start, end: end, store: store)
                async let gct = Self.series(.runningGroundContactTime, unit: .secondUnit(with: .milli), cumulative: false, interval: 10, start: start, end: end, store: store)
                d.cadence = try await steps.map { TimedValue(t: $0.t, v: $0.v * 6) }.filter { $0.v > 40 }
                d.strideLength = try await stride
                d.verticalOscillation = try await vo
                d.groundContactTime = try await gct
            }
        }

        Self.applyEvents(w, to: &d)

        // Treadmill / indoor runs often lack GPS and sometimes distance samples: rebuild a distance timeline.
        if d.distance.count < 3, d.route.count < 2, sport.usesPace {
            let speed = try await Self.series(.runningSpeed, unit: HKUnit.meter().unitDivided(by: .second()),
                                          cumulative: false, interval: 5, start: start, end: end, store: store)
            if speed.count > 3 {
                var cum = 0.0
                var out = [TimedValue(t: speed[0].t, v: 0)]
                for i in 1..<speed.count {
                    let dt = min(speed[i].t - speed[i - 1].t, 15)
                    cum += speed[i - 1].v * dt
                    out.append(TimedValue(t: speed[i].t, v: cum))
                }
                d.distance = out
            }
        }
        if d.distance.count < 3, d.route.count < 2, summary.distance > 100 {
            // Last resort: spread the workout's total distance evenly over active time.
            let total = w.endDate.timeIntervalSince(start)
            d.distance = stride(from: 0.0, through: total, by: 10).map { TimedValue(t: $0, v: summary.distance * $0 / total) }
        }
        // Match the workout's official distance (Watch recalibrates indoor distance at the end).
        if summary.distance > 100, let last = d.distance.last?.v, last > 0, d.route.count < 2,
           abs(last - summary.distance) / summary.distance > 0.01 {
            let k = summary.distance / last
            d.distance = d.distance.map { TimedValue(t: $0.t, v: $0.v * k) }
        }
        return d.finalized()
    }

    private static func applyEvents(_ w: HKWorkout, to d: inout ActivityDetail) {
        let start = w.startDate
        var pauseStart: Double?
        var segments: [Lap] = []
        var laps: [Lap] = []
        for e in w.workoutEvents ?? [] {
            let s = e.dateInterval.start.timeIntervalSince(start)
            let en = e.dateInterval.end.timeIntervalSince(start)
            switch e.type {
            case .pause, .motionPaused:
                if pauseStart == nil { pauseStart = s }
            case .resume, .motionResumed:
                if let ps = pauseStart { d.pauses.append(Lap(start: ps, end: s)); pauseStart = nil }
            case .segment:
                if en > s { segments.append(Lap(start: s, end: en)) }
            case .lap:
                if en > s { laps.append(Lap(start: s, end: en)) }
            default:
                break
            }
        }
        if let ps = pauseStart { d.pauses.append(Lap(start: ps, end: w.endDate.timeIntervalSince(start))) }
        let chosen = segments.count > 1 ? segments : laps
        d.laps = chosen.sorted { $0.start < $1.start }
    }

    private static func cumulative(_ increments: [TimedValue]) -> [TimedValue] {
        guard !increments.isEmpty else { return [] }
        var out = [TimedValue(t: max(0, increments[0].t - 3), v: 0)]
        var sum = 0.0
        for inc in increments {
            sum += inc.v
            out.append(TimedValue(t: inc.t, v: sum))
        }
        return out
    }

    /// Health data is encrypted while the iPhone is locked: reads fail rather than return nothing, and a workout
    /// read then must be retried later, not saved as having no route or heart rate.
    static func rethrowIfLocked(_ error: Error) throws {
        if (error as? HKError)?.code == .errorDatabaseInaccessible { throw SourceError.locked }
    }

    private static func route(for w: HKWorkout, store: HKHealthStore) async throws -> [RoutePoint] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workoutRoute(HKQuery.predicateForObjects(from: w))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let routes: [HKWorkoutRoute]
        do { routes = try await descriptor.result(for: store) } catch { try rethrowIfLocked(error); return [] }
        var points: [RoutePoint] = []
        for r in routes {
            let query = HKWorkoutRouteQueryDescriptor(r)
            do {
                for try await loc in query.results(for: store) {
                    guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 50 else { continue }
                    points.append(RoutePoint(
                        lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                        alt: loc.altitude, t: loc.timestamp.timeIntervalSince(w.startDate), d: 0
                    ))
                }
            } catch {
                try rethrowIfLocked(error)
                continue
            }
        }
        return points.sorted { $0.t < $1.t }
    }

    /// Bucketed statistics; Health de-duplicates overlapping sources (e.g. Watch + iPhone) for us.
    private static func series(_ id: HKQuantityTypeIdentifier, unit: HKUnit, cumulative: Bool, interval: Int,
                               start: Date, end: Date, store: HKHealthStore) async throws -> [TimedValue] {
        let type = HKQuantityType(id)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: cumulative ? .cumulativeSum : .discreteAverage,
            anchorDate: start,
            intervalComponents: DateComponents(second: interval)
        )
        let collection: HKStatisticsCollection
        do { collection = try await descriptor.result(for: store) } catch { try rethrowIfLocked(error); return [] }
        var out: [TimedValue] = []
        for s in collection.statistics() {
            let q = cumulative ? s.sumQuantity() : s.averageQuantity()
            guard let q else { continue }
            let t = cumulative ? s.endDate.timeIntervalSince(start) : s.startDate.timeIntervalSince(start) + Double(interval) / 2
            out.append(TimedValue(t: t, v: q.doubleValue(for: unit)))
        }
        return out
    }

    // MARK: Trends

    func loadTrends() async -> HealthTrends {
        guard Self.isAvailable else { return HealthTrends() }
        let end = Date()
        let start = Calendar.current.date(byAdding: .year, value: -2, to: end) ?? end
        let store = self.store
        async let vo2 = Self.daily(.vo2Max, unit: HKUnit(from: "ml/kg*min"), start: start, end: end, store: store)
        async let rhr = Self.daily(.restingHeartRate, unit: Self.bpm, start: start, end: end, store: store)
        async let hrv = Self.daily(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), start: start, end: end, store: store)
        async let weight = Self.daily(.bodyMass, unit: .gramUnit(with: .kilo), start: start, end: end, store: store)
        var t = HealthTrends()
        t.vo2Max = await vo2
        t.restingHR = await rhr
        t.hrv = await hrv
        t.weight = await weight
        t.sleep = await Self.sleep(store: store, days: 60)
        if let comps = try? store.dateOfBirthComponents() {
            t.birthDate = Calendar.current.date(from: comps)
        }
        return t
    }

    /// Hours asleep per night. Overlapping samples (Watch + iPhone + other apps) are merged so time isn't double counted.
    private static func sleep(store: HKHealthStore, days: Int) async -> [DatedValue] {
        let cal = Calendar.current
        let end = Date()
        guard let start = cal.date(byAdding: .day, value: -days, to: end) else { return [] }
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                                HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        // Night = the day you woke up; anything ending before 6 pm counts toward that morning.
        var byNight: [Date: [(Date, Date)]] = [:]
        for s in samples where asleep.contains(s.value) {
            let night = cal.startOfDay(for: s.endDate.addingTimeInterval(6 * 3600))
            byNight[night, default: []].append((s.startDate, s.endDate))
        }
        return byNight.map { night, intervals in
            var total = 0.0
            var current: (Date, Date)?
            for iv in intervals.sorted(by: { $0.0 < $1.0 }) {
                if let c = current, iv.0 <= c.1 {
                    current = (c.0, max(c.1, iv.1))
                } else {
                    if let c = current { total += c.1.timeIntervalSince(c.0) }
                    current = iv
                }
            }
            if let c = current { total += c.1.timeIntervalSince(c.0) }
            return DatedValue(date: night, value: total / 3600)
        }
        .filter { $0.value >= 1 }
        .sorted { $0.date < $1.date }
    }

    private static func daily(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date, store: HKHealthStore) async -> [DatedValue] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
            options: .discreteAverage,
            anchorDate: Calendar.current.startOfDay(for: start),
            intervalComponents: DateComponents(day: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else { return [] }
        return collection.statistics().compactMap { s in
            s.averageQuantity().map { DatedValue(date: s.startDate, value: $0.doubleValue(for: unit)) }
        }
    }
}
