#if DEBUG && targetEnvironment(simulator)
import Foundation
import HealthKit
import CoreLocation

/// Simulator-only: writes a few real HKWorkouts (with route + samples) so the HealthKit import path can be tested.
enum HealthSeeder {
    static func seed() async throws {
        let store = HKHealthStore()
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hrType = HKQuantityType(.heartRate)
        let distType = HKQuantityType(.distanceWalkingRunning)
        let powerType = HKQuantityType(.runningPower)
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), hrType, distType, powerType,
                                        HKQuantityType(.activeEnergyBurned)]
        try await store.requestAuthorization(toShare: share, read: [])

        let specs = DemoGenerator.makeSpecs().filter { $0.sport == .run && !$0.indoor }.suffix(4)
        for spec in specs {
            let d = DemoGenerator.detail(for: spec)
            guard let lastT = d.distance.last?.t else { continue }
            let end = spec.start.addingTimeInterval(lastT)
            let config = HKWorkoutConfiguration()
            config.activityType = .running
            config.locationType = .outdoor
            let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
            try await builder.beginCollection(at: spec.start)

            var samples: [HKSample] = []
            for (i, hr) in d.heartRate.enumerated() where i % 3 == 0 {
                let t = spec.start.addingTimeInterval(hr.t)
                samples.append(HKQuantitySample(type: hrType, quantity: HKQuantity(unit: bpm, doubleValue: hr.v), start: t, end: t))
            }
            var prevT = 0.0, prevD = 0.0
            for p in d.distance where p.t - prevT >= 10 {
                samples.append(HKQuantitySample(type: distType, quantity: HKQuantity(unit: .meter(), doubleValue: p.v - prevD),
                                                start: spec.start.addingTimeInterval(prevT), end: spec.start.addingTimeInterval(p.t)))
                prevT = p.t
                prevD = p.v
            }
            for (i, w) in d.power.enumerated() where i % 3 == 0 {
                let t = spec.start.addingTimeInterval(w.t)
                samples.append(HKQuantitySample(type: powerType, quantity: HKQuantity(unit: .watt(), doubleValue: w.v), start: t, end: t))
            }
            try await builder.addSamples(samples)
            try await builder.addMetadata([HKMetadataKeyIndoorWorkout: false])
            try await builder.endCollection(at: end)
            guard let workout = try await builder.finishWorkout() else { continue }

            let routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
            let locations = d.route.map {
                CLLocation(coordinate: $0.coordinate, altitude: $0.alt, horizontalAccuracy: 5, verticalAccuracy: 3,
                           timestamp: spec.start.addingTimeInterval($0.t))
            }
            try await routeBuilder.insertRouteData(locations)
            _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
        }
    }
}
#endif
