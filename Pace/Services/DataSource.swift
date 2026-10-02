import Foundation

protocol ActivityDataSource: Sendable {
    func requestAuthorization() async throws
    func loadSummaries() async throws -> [ActivitySummary]
    /// `full` loads every series (running dynamics etc.); otherwise only what analysis needs.
    func loadDetail(for summary: ActivitySummary, full: Bool) async throws -> ActivityDetail
    func loadTrends() async -> HealthTrends
}

enum SourceError: LocalizedError {
    case unavailable
    case notFound
    case locked

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Health isn't available on this device."
        case .notFound: "This workout is no longer in Apple Health."
        case .locked: "Apple Health can't be read while your iPhone is locked."
        }
    }
}

enum Persistence {
    static var directory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pace", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        let url = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        let url = directory.appendingPathComponent(name)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func saveInBackground<T: Encodable & Sendable>(_ value: T, to name: String) {
        Task.detached(priority: .utility) { save(value, to: name) }
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
}
