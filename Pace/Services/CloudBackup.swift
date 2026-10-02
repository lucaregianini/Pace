import Foundation

/// Backs up everything you create in Pace (notes, titles, merges, gear, goals, segments, plans, settings) to iCloud
/// key-value storage, and restores it on a new device or after reinstalling. Workouts themselves live in Apple Health.
@MainActor
enum CloudBackup {
    private static let dataKey = "userData"
    private static let dateKey = "modifiedAt"
    private static let maxBytes = 900_000
    private static var store: NSUbiquitousKeyValueStore { .default }
    private static var pending: Task<Void, Never>?
    private static var observer: NSObjectProtocol?

    enum Status: Equatable {
        case off, upToDate(Date), tooLarge, unavailable
    }

    static var lastBackup: Date? {
        get { UserDefaults.standard.object(forKey: "cloudLastBackup") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "cloudLastBackup") }
    }

    static var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    static func status(_ user: UserData) -> Status {
        guard user.iCloudBackup else { return .off }
        guard isAvailable else { return .unavailable }
        if let size = try? JSONEncoder().encode(user).count, size > maxBytes { return .tooLarge }
        return lastBackup.map { .upToDate($0) } ?? .upToDate(Date())
    }

    static func start(_ model: AppModel) {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                          object: store, queue: .main) { _ in
            Task { @MainActor in restoreIfNewer(model) }
        }
        store.synchronize()
        restoreIfNewer(model)
    }

    /// Debounced so rapid edits produce one upload.
    static func backup(_ user: UserData) {
        guard user.iCloudBackup else { return }
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(user), data.count <= maxBytes else { return }
            store.set(data, forKey: dataKey)
            store.set((user.modifiedAt ?? Date()).timeIntervalSince1970, forKey: dateKey)
            store.synchronize()
            lastBackup = Date()
        }
    }

    static func cloudCopy() -> UserData? {
        guard let data = store.data(forKey: dataKey) else { return nil }
        return try? JSONDecoder().decode(UserData.self, from: data)
    }

    static func restoreIfNewer(_ model: AppModel) {
        guard model.user.iCloudBackup, let cloud = cloudCopy(), let cloudDate = cloud.modifiedAt else { return }
        let local = model.user.modifiedAt ?? .distantPast
        guard cloudDate > local.addingTimeInterval(1) else { return }
        model.applyCloudBackup(cloud)
    }

    /// Explicit restore from Settings.
    @discardableResult
    static func restoreNow(_ model: AppModel) -> Bool {
        store.synchronize()
        guard let cloud = cloudCopy() else { return false }
        model.applyCloudBackup(cloud)
        return true
    }
}
