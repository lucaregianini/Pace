import Foundation

/// Realistic, deterministic sample training history (used on the Simulator and for exploring the app).
actor DemoSource: ActivityDataSource {
    private var specs: [UUID: DemoSpec] = [:]
    private var cached: [ActivitySummary]?

    func requestAuthorization() async throws {}

    func loadSummaries() async throws -> [ActivitySummary] {
        if let cached { return cached }
        var out: [ActivitySummary] = []
        for spec in DemoGenerator.makeSpecs() {
            specs[spec.id] = spec
            let detail = DemoGenerator.detail(for: spec)
            out.append(DemoGenerator.summary(for: spec, detail: detail))
        }
        out.sort { $0.start > $1.start }
        cached = out
        return out
    }

    func loadDetail(for summary: ActivitySummary, full: Bool) async throws -> ActivityDetail {
        if specs.isEmpty { _ = try await loadSummaries() }
        guard let spec = specs[summary.id] else { throw SourceError.notFound }
        return DemoGenerator.detail(for: spec)
    }

    func loadTrends() async -> HealthTrends {
        DemoGenerator.trends()
    }
}

struct DemoSpec: Sendable {
    enum Kind: Sendable { case easy, recovery, tempo, intervals, long, race, ride, walk, hike, strength, yoga, hiit }
    let id: UUID
    let sport: Sport
    let kind: Kind
    let start: Date
    let targetDistance: Double
    let duration: Double
    let route: Int
    let indoor: Bool
    let fitness: Double
    let seed: UInt64
}

struct SplitMix64 {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func double() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * double() }
    mutating func chance(_ p: Double) -> Bool { double() < p }
    mutating func gaussian() -> Double {
        let u1 = max(1e-9, double()), u2 = double()
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }
}

enum DemoGenerator {
    static let center = (lat: 45.4729, lon: 9.1770)
    static let maxHR = 192.0

    struct RouteTemplate {
        let offsetE: Double, offsetN: Double, radius: Double, phase: Double
        let altAmp: Double, altWaves: Double
    }

    static let routes: [RouteTemplate] = [
        .init(offsetE: 0, offsetN: 0, radius: 520, phase: 0.3, altAmp: 6, altWaves: 2),        // 0 short park loop
        .init(offsetE: 900, offsetN: -400, radius: 820, phase: 1.1, altAmp: 12, altWaves: 3),  // 1 5k-ish
        .init(offsetE: -1200, offsetN: 700, radius: 1300, phase: 2.0, altAmp: 18, altWaves: 2), // 2 8k
        .init(offsetE: 1800, offsetN: 1500, radius: 1900, phase: 0.7, altAmp: 25, altWaves: 3), // 3 12k
        .init(offsetE: 0, offsetN: -2600, radius: 3300, phase: 1.6, altAmp: 30, altWaves: 4),  // 4 long
        .init(offsetE: 6000, offsetN: 7000, radius: 7000, phase: 0.9, altAmp: 90, altWaves: 3), // 5 ride
        .init(offsetE: -9000, offsetN: 5000, radius: 9500, phase: 2.4, altAmp: 140, altWaves: 4), // 6 big ride
        .init(offsetE: 12000, offsetN: -16000, radius: 2400, phase: 0.2, altAmp: 260, altWaves: 1.5), // 7 hike
    ]

    struct Geometry {
        let xs: [Double], ys: [Double], cum: [Double]
        var length: Double { cum.last ?? 0 }
    }

    static let geometries: [Geometry] = routes.map { r in
        var xs: [Double] = [], ys: [Double] = [], cum: [Double] = []
        let n = 240
        for k in 0...n {
            let a = 2 * Double.pi * Double(k) / Double(n)
            let rad = r.radius * (1 + 0.22 * sin(3 * a + r.phase) + 0.08 * cos(5 * a + 2 * r.phase) + 0.03 * sin(11 * a))
            let x = r.offsetE + rad * cos(a), y = r.offsetN + rad * sin(a) * 0.8
            if let lx = xs.last, let ly = ys.last {
                cum.append(cum.last! + hypot(x - lx, y - ly))
            } else {
                cum.append(0)
            }
            xs.append(x); ys.append(y)
        }
        return Geometry(xs: xs, ys: ys, cum: cum)
    }

    static func position(route: Int, s: Double) -> (lat: Double, lon: Double, alt: Double, grade: Double) {
        let g = geometries[route], r = routes[route]
        let L = g.length
        let u = s.truncatingRemainder(dividingBy: L)
        var lo = 0, hi = g.cum.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if g.cum[mid] <= u { lo = mid } else { hi = mid }
        }
        let f = g.cum[hi] == g.cum[lo] ? 0 : (u - g.cum[lo]) / (g.cum[hi] - g.cum[lo])
        let x = g.xs[lo] + (g.xs[hi] - g.xs[lo]) * f
        let y = g.ys[lo] + (g.ys[hi] - g.ys[lo]) * f
        let w = 2 * Double.pi * r.altWaves / L
        let alt = 120 + r.altAmp * sin(w * u + r.phase) + r.altAmp * 0.3 * sin(3.1 * w * u)
        let grade = r.altAmp * w * cos(w * u + r.phase) + r.altAmp * 0.3 * 3.1 * w * cos(3.1 * w * u)
        let lat = center.lat + y / 111_320
        let lon = center.lon + x / (111_320 * cos(center.lat * .pi / 180))
        return (lat, lon, alt, grade)
    }

    // MARK: Schedule

    static func makeSpecs() -> [DemoSpec] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let totalDays = 330
        var specs: [DemoSpec] = []
        let raceDays: [Int: (Double, Int)] = [152: (5000, 1), 73: (21097.5, 4), 24: (10000, 2)]

        for back in stride(from: totalDays, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let dayNum = Int(day.timeIntervalSince1970 / 86400)
            var rng = SplitMix64(state: UInt64(dayNum) &* 7919)
            let weekday = cal.component(.weekday, from: day) // 1 = Sunday
            let fitness = 1 - Double(back) / Double(totalDays)
            var slot = 0

            func add(_ sport: Sport, _ kind: DemoSpec.Kind, hour: Double, distance: Double = 0, duration: Double = 0,
                     route: Int = 0, indoor: Bool = false) {
                if back == 0 && hour > Double(cal.component(.hour, from: Date())) - 2 { return }
                let id = UUID(uuidString: String(format: "D0000000-0000-4000-8%03X-%012X", slot, dayNum))!
                slot += 1
                let start = day.addingTimeInterval(hour * 3600 + rng.range(0, 1800))
                specs.append(DemoSpec(id: id, sport: sport, kind: kind, start: start, targetDistance: distance,
                                      duration: duration, route: route, indoor: indoor, fitness: fitness, seed: rng.next()))
            }

            if let race = raceDays[back] {
                add(.run, .race, hour: 8.5, distance: race.0, route: race.1)
                continue
            }
            #if DEBUG
            // `-demoTired`: a hard block over the last four days, to exercise fatigue handling.
            if ProcessInfo.processInfo.arguments.contains("-demoTired"), (1...4).contains(back) {
                add(.run, back % 2 == 0 ? .intervals : .tempo, hour: 6.5, distance: 14000, route: 3)
                add(.run, .long, hour: 17, distance: 16000, route: 4)
                continue
            }
            #endif
            // A down week every 4th week and a short break mid-history.
            let downWeek = (back / 7) % 4 == 0
            if back > 200 && back < 211 { if rng.chance(0.2) { add(.walk, .walk, hour: 17, distance: rng.range(3000, 6000), route: 0) }; continue }

            switch weekday {
            case 1:
                if rng.chance(0.88) {
                    let d = (14000 + 9000 * fitness + rng.range(-1500, 2500)) * (downWeek ? 0.7 : 1)
                    add(.run, .long, hour: 8, distance: d, route: 4)
                }
            case 2:
                if rng.chance(0.55) { add(.strength, .strength, hour: 18.5, duration: rng.range(2400, 3600)) }
            case 3:
                if rng.chance(0.82) {
                    add(.run, downWeek ? .easy : .intervals, hour: 6.5, distance: rng.range(8000, 10500), route: 2,
                        indoor: rng.chance(0.12))
                }
            case 4:
                if rng.chance(0.78) {
                    add(.run, .easy, hour: rng.chance(0.5) ? 6.5 : 18, distance: rng.range(5200, 8500), route: 1,
                        indoor: rng.chance(0.1))
                }
                if rng.chance(0.25) { add(.walk, .walk, hour: 12.5, distance: rng.range(2500, 5000), route: 0) }
            case 5:
                if rng.chance(0.78) {
                    add(.run, downWeek ? .easy : .tempo, hour: 6.5, distance: rng.range(9500, 12500), route: 3)
                }
            case 6:
                if rng.chance(0.4) { add(.yoga, .yoga, hour: 19, duration: rng.range(1800, 3000)) }
                if rng.chance(0.3) { add(.run, .recovery, hour: 7, distance: rng.range(3200, 5000), route: 0) }
                if rng.chance(0.25) { add(.hiit, .hiit, hour: 18, duration: rng.range(1200, 2100)) }
            case 7:
                if rng.chance(0.15) {
                    add(.hike, .hike, hour: 9, distance: rng.range(9000, 15000), route: 7)
                } else if rng.chance(0.78) {
                    let big = rng.chance(0.35)
                    add(.ride, .ride, hour: 9, distance: big ? rng.range(55000, 85000) : rng.range(30000, 48000), route: big ? 6 : 5)
                }
            default:
                break
            }
        }
        return specs
    }

    // MARK: Series

    static func detail(for spec: DemoSpec) -> ActivityDetail {
        var rng = SplitMix64(state: spec.seed)
        var d = ActivityDetail()
        let dt = 2.0
        let rest = 54 - 5 * spec.fitness
        let reserve = maxHR - rest
        let vT = 3.55 + 0.5 * spec.fitness // threshold speed (m/s)
        let ftp = 205 + 45 * spec.fitness
        var hr = rest + 25
        var t = 0.0, s = 0.0
        let hasDistance = spec.sport.tracksDistance
        let maxDuration = hasDistance ? 6 * 3600.0 : spec.duration

        func profile(_ t: Double, _ progress: Double) -> Double {
            switch spec.kind {
            case .easy: return 0.79 + 0.02 * sin(t / 97)
            case .recovery: return 0.72
            case .long: return 0.80 + 0.03 * progress
            case .tempo:
                return progress < 0.15 || progress > 0.88 ? 0.8 : 1.0
            case .intervals:
                if progress < 0.18 || progress > 0.85 { return 0.78 }
                return (t.truncatingRemainder(dividingBy: 270)) < 180 ? 1.12 : 0.65
            case .race:
                return spec.targetDistance > 20000 ? 0.97 : spec.targetDistance > 9000 ? 1.03 : 1.08
            default: return 1
            }
        }

        while t <= maxDuration {
            if hasDistance && s >= spec.targetDistance { break }
            let progress = hasDistance ? s / max(1, spec.targetDistance) : t / max(1, spec.duration)
            let pos = position(route: spec.route, s: s)
            let grade = spec.indoor ? 0 : max(-0.06, min(0.06, pos.grade * 0.6))
            var speed = 0.0
            var effort = 0.0 // fraction of threshold
            var power = 0.0

            switch spec.sport {
            case .run:
                speed = vT * profile(t, progress) * (1 - 1.2 * grade) * (1 + 0.02 * rng.gaussian())
                effort = speed / vT * (1 + 2.5 * grade)
                power = 72 * speed * 1.04 + 72 * 9.81 * grade * speed * 0.5
                let cadence = 160 + 16 * min(1.2, speed / vT) + 2 * rng.gaussian()
                d.cadence.append(TimedValue(t: t, v: cadence))
                d.power.append(TimedValue(t: t, v: max(0, power + 6 * rng.gaussian())))
                if Int(t) % 10 == 0 {
                    d.strideLength.append(TimedValue(t: t, v: speed / (cadence / 60)))
                    d.verticalOscillation.append(TimedValue(t: t, v: 9.6 - 1.1 * speed / vT + 0.3 * rng.gaussian()))
                    d.groundContactTime.append(TimedValue(t: t, v: 300 - 65 * speed / vT + 6 * rng.gaussian()))
                }
            case .ride:
                speed = (7.2 + 1.3 * spec.fitness) * (1 - 5 * grade) * (1 + 0.05 * sin(t / 211)) * (1 + 0.03 * rng.gaussian())
                speed = max(2.5, min(16, speed))
                power = 0.5 * 1.2 * 0.38 * pow(speed, 3) + 76 * 9.81 * grade * speed + 0.005 * 76 * 9.81 * speed
                power = max(0, power + 15 * rng.gaussian())
                effort = power / ftp
                d.power.append(TimedValue(t: t, v: power))
                d.cadence.append(TimedValue(t: t, v: power < 20 ? 0 : 84 + 5 * rng.gaussian()))
            case .walk:
                speed = 1.45 * (1 - 1.5 * grade) * (1 + 0.04 * rng.gaussian())
                effort = 0.45 + 2 * max(0, grade)
                d.cadence.append(TimedValue(t: t, v: 112 + 3 * rng.gaussian()))
            case .hike:
                speed = 1.25 * (1 - 3.5 * grade) * (1 + 0.05 * rng.gaussian())
                speed = max(0.5, speed)
                effort = 0.5 + 4 * max(0, grade)
                d.cadence.append(TimedValue(t: t, v: 100 + 4 * rng.gaussian()))
            case .strength:
                effort = 0.45 + 0.25 * max(0, sin(t / 50))
            case .hiit:
                effort = t.truncatingRemainder(dividingBy: 90) < 45 ? 1.05 : 0.6
            default:
                effort = 0.35
            }

            let target = rest + reserve * min(1.0, max(0.2, 0.22 + 0.62 * effort * effort + 0.04 * t / 3600))
            hr += (target - hr) * (1 - exp(-dt / 28))
            d.heartRate.append(TimedValue(t: t, v: (hr + 1.5 * rng.gaussian()).rounded()))

            if hasDistance {
                s += speed * dt
                d.distance.append(TimedValue(t: t + dt, v: s))
                if !spec.indoor && Int(t) % 2 == 0 {
                    let p = position(route: spec.route, s: s)
                    d.route.append(RoutePoint(lat: p.lat + rng.gaussian() * 0.000012, lon: p.lon + rng.gaussian() * 0.000012,
                                              alt: p.alt + rng.gaussian() * 0.6, t: t + dt, d: s))
                }
            }
            t += dt
        }
        if hasDistance, !d.distance.isEmpty { d.distance.insert(TimedValue(t: 0, v: 0), at: 0) }
        if spec.kind == .intervals {
            // Watch-style laps for the reps.
            var laps: [Lap] = []
            var lt = 0.0
            let total = t
            while lt < total { laps.append(Lap(start: lt, end: min(total, lt + 540))); lt += 540 }
            d.laps = laps
        }
        return d.finalized()
    }

    static func summary(for spec: DemoSpec, detail d: ActivityDetail) -> ActivitySummary {
        let duration = max(d.heartRate.last?.t ?? spec.duration, 60)
        let distance = d.distance.last?.v ?? 0
        let avgHR = SeriesMath.mean(d.heartRate)
        let elevation = d.route.count > 10 ? SeriesMath.elevationGain(d.route.map(\.alt)) : nil
        let avgPower = SeriesMath.mean(d.power)
        let energy: Double = switch spec.sport {
        case .run: distance / 1000 * 72 * 1.03
        case .ride: (avgPower ?? 150) * duration / 1000 * 1.05
        default: duration / 60 * max(2.5, ((avgHR ?? 90) - 55) / 10)
        }
        var rng = SplitMix64(state: spec.seed ^ 0xABCDEF)
        let month = Calendar.current.component(.month, from: spec.start)
        let seasonal = 13 - 11 * cos(Double(month - 1) / 12 * 2 * .pi)
        return ActivitySummary(
            id: spec.id, sport: spec.sport, isIndoor: spec.indoor,
            start: spec.start, end: spec.start.addingTimeInterval(duration), movingTime: duration,
            distance: distance, energy: energy, elevationGain: elevation,
            avgHR: avgHR, maxHR: d.heartRate.map(\.v).max(),
            avgPower: avgPower, avgCadence: SeriesMath.mean(d.cadence),
            temperature: spec.indoor || !spec.sport.tracksDistance ? nil : seasonal + rng.range(-4, 4),
            humidity: spec.indoor || !spec.sport.tracksDistance ? nil : rng.range(40, 85),
            sourceName: "Apple Watch (Sample)"
        )
    }

    static func trends() -> HealthTrends {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var rng = SplitMix64(state: 42)
        var t = HealthTrends()
        for back in stride(from: 400, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let f = 1 - Double(min(back, 330)) / 330
            t.restingHR.append(DatedValue(date: day, value: (54 - 5 * f + 1.5 * rng.gaussian()).rounded()))
            t.hrv.append(DatedValue(date: day, value: max(20, 48 + 16 * f + 9 * rng.gaussian())))
            if back % 4 == 0 { t.vo2Max.append(DatedValue(date: day, value: 46.5 + 5 * f + 0.4 * rng.gaussian())) }
            if back % 3 == 0 { t.weight.append(DatedValue(date: day, value: 73.5 - 1.8 * f + 0.35 * rng.gaussian())) }
            if back <= 60 { t.sleep.append(DatedValue(date: day, value: max(4.5, min(9.5, 7.2 + 0.7 * rng.gaussian())))) }
        }
        t.birthDate = cal.date(byAdding: .year, value: -29, to: today)
        return t
    }
}
