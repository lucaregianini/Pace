import Foundation

struct EffortDefinition: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let meters: Double
}

enum Efforts {
    static let running: [EffortDefinition] = [
        .init(id: "400m", name: "400m", meters: 400),
        .init(id: "halfmile", name: "½ mile", meters: 804.672),
        .init(id: "1k", name: "1K", meters: 1000),
        .init(id: "1mi", name: "1 mile", meters: 1609.344),
        .init(id: "2mi", name: "2 mile", meters: 3218.688),
        .init(id: "5k", name: "5K", meters: 5000),
        .init(id: "10k", name: "10K", meters: 10000),
        .init(id: "15k", name: "15K", meters: 15000),
        .init(id: "10mi", name: "10 mile", meters: 16093.44),
        .init(id: "20k", name: "20K", meters: 20000),
        .init(id: "half", name: "Half Marathon", meters: 21097.5),
        .init(id: "30k", name: "30K", meters: 30000),
        .init(id: "marathon", name: "Marathon", meters: 42195),
    ]

    static let cycling: [EffortDefinition] = [
        .init(id: "ride5k", name: "5 km", meters: 5000),
        .init(id: "ride10k", name: "10 km", meters: 10000),
        .init(id: "ride20k", name: "20 km", meters: 20000),
        .init(id: "ride40k", name: "40 km", meters: 40000),
        .init(id: "ride50k", name: "50 km", meters: 50000),
        .init(id: "ride100k", name: "100 km", meters: 100000),
        .init(id: "ride100mi", name: "100 miles", meters: 160934.4),
    ]

    static let powerDurations = [5, 15, 30, 60, 120, 300, 600, 1200, 1800, 3600]

    static func definitions(for sport: Sport) -> [EffortDefinition] {
        switch sport {
        case .run: running
        case .ride: cycling
        default: []
        }
    }

    static func definition(id: String) -> EffortDefinition? {
        (running + cycling).first { $0.id == id }
    }

    static func durationLabel(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds)s" : seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
    }
}
