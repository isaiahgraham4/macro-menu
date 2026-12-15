import Foundation

/// Keeps a copy of everything in your iCloud Drive app folder so your other devices can pick it up.
/// The newest copy wins. If both this device and iCloud changed since the last sync, the two are merged so nothing is lost
/// (a deletion made on the other device may come back in that case).
@MainActor @Observable
final class CloudSync {
    static let enabledKey = "icloud.enabled"
    private static let dirtyKey = "icloud.dirty"
    private static let remoteKey = "icloud.lastRemote"
    nonisolated private static let containerID = "iCloud.com.isaiahgraham.MacroMenu"

    struct Snapshot: Codable, Sendable {
        var modified: Date
        var data: AppData
    }

    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey); if enabled { schedule(after: 0) } }
    }
    private(set) var lastSynced: Date?
    private(set) var problem: String?
    private(set) var syncing = false
    weak var store: AppStore?
    private var pending: Task<Void, Never>?
    /// A change saved while a sync was running, so another sync follows it.
    private var changedWhileSyncing = false

    init() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true, Self.dirtyKey: true])
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        lastSynced = UserDefaults.standard.object(forKey: Self.remoteKey) as? Date
    }

    /// Something changed on this device; upload it shortly.
    func markDirty() {
        UserDefaults.standard.set(true, forKey: Self.dirtyKey)
        guard !syncing else { changedWhileSyncing = true; return }
        schedule(after: 2)
    }

    func schedule(after seconds: Double) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    /// The sync under way, so a second call waits for it and deleting the iCloud copy can let it finish first.
    private var running: Task<Void, Never>?

    func sync() async {
        if let running { return await running.value }
        let task = Task { await run() }
        running = task
        await task.value
        running = nil
    }

    private func run() async {
        guard enabled, !syncing, let store, store.loadError == nil else { return }
        syncing = true; changedWhileSyncing = false
        defer {
            syncing = false
            // The upload may have cleared the flag after that change was saved.
            if changedWhileSyncing { changedWhileSyncing = false; UserDefaults.standard.set(true, forKey: Self.dirtyKey); schedule(after: 2) }
        }
        guard let file = await Self.fileURL() else {
            problem = String(localized: "Sign in to iCloud and turn on iCloud Drive in the Settings app to sync."); return
        }
        let remote: Snapshot?
        do { remote = try await Self.read(file) }
        catch is NotDownloaded {
            // The iCloud copy is there but not on this device yet. Uploading now could replace it, so try again later.
            problem = String(localized: "Waiting for your iCloud copy to download."); schedule(after: 30); return
        } catch { problem = String(localized: "Couldn’t read your iCloud copy. \(error.localizedDescription)"); return }
        // Sync was turned off (Delete all my data) while iCloud was being read: take nothing in and upload nothing.
        guard enabled else { return }
        // Read only now: a change saved while the iCloud copy was being read must be merged, not replaced by it.
        let defaults = UserDefaults.standard
        let dirty = defaults.bool(forKey: Self.dirtyKey)
        let lastRemote = defaults.object(forKey: Self.remoteKey) as? Date

        // A fresh install has nothing worth merging (only default targets), so it just takes the iCloud copy.
        let fresh = store.data.foods.isEmpty && store.data.logs.isEmpty && store.data.meals.isEmpty && store.data.weightLog.isEmpty && store.data.measurementLog.isEmpty && store.data.water == nil && store.data.plans == nil && store.data.checkIns == nil
        var upload: AppData?
        if let remote, remote.data.isValid, !Self.same(remote.modified, lastRemote) {
            if dirty && !fresh {
                // Both sides changed: keep everything from both. An item changed on this device since the last sync keeps
                // this device's version; anything else takes iCloud's.
                var merged = AppStore.merged(store.data, remote.data, premium: Premium.isUnlocked)
                if let base = Self.readBase() { merged = AppStore.keepingLocalEdits(merged, local: store.data, base: base) }
                merged.tray = store.data.tray
                guard store.applySynced(merged) else { problem = String(localized: "Couldn’t save synced data on this device."); return }
                upload = merged
            } else {
                // The meal being built stays on each device.
                var incoming = remote.data.keepingHealthWeights(from: store.data); incoming.tray = store.data.tray
                // An edited iCloud copy can't turn on the calorie bank or open days without Even Leanrrr.
                if !Premium.isUnlocked { incoming.calorieBank = CalorieBank.withoutPremium(incoming.calorieBank, over: store.data.calorieBank) }
                guard store.applySynced(incoming) else { problem = String(localized: "Couldn’t save synced data on this device."); return }
                Self.saveBase(remote.data)
                defaults.set(remote.modified, forKey: Self.remoteKey)
                lastSynced = remote.modified; problem = nil
                return
            }
        } else if (dirty || remote == nil) && !(fresh && lastRemote == nil) {
            // Never synced and nothing saved yet: iCloud may not have listed the other devices' copy yet,
            // and uploading the defaults would replace it.
            upload = store.data
        }
        guard let upload else { problem = nil; return }
        // Whole seconds, because that's all the iCloud copy keeps; otherwise our own upload looks like
        // a change from another device and the next sync merges it back in, undoing deletions.
        // Weights read from Apple Health stay on the device (Apple's rule for HealthKit data).
        let snapshot = Snapshot(modified: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)), data: upload.forICloud)
        do { try await Self.write(snapshot, to: file) } catch { problem = String(localized: "Couldn’t upload to iCloud. \(error.localizedDescription)"); return }
        Self.saveBase(snapshot.data)
        defaults.set(snapshot.modified, forKey: Self.remoteKey)
        defaults.set(false, forKey: Self.dirtyKey)
        lastSynced = snapshot.modified; problem = nil
    }

    /// Deletes the copy in iCloud and turns sync off on this device, so copies on other devices aren't pulled back in.
    /// Returns false if iCloud couldn't be reached.
    @discardableResult func deleteCopy() async -> Bool {
        pending?.cancel()
        enabled = false
        // A sync under way stops at its next check, but an upload already started finishes, so let it land before deleting.
        await running?.value
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.remoteKey); defaults.set(false, forKey: Self.dirtyKey)
        try? FileManager.default.removeItem(at: Self.baseURL)
        lastSynced = nil; problem = nil
        guard let file = await Self.fileURL() else { return false }
        return await Task.detached {
            guard FileManager.default.fileExists(atPath: file.path) || FileManager.default.isUbiquitousItem(at: file) else { return true }
            var coordinationError: NSError?
            var removed = false
            NSFileCoordinator().coordinate(writingItemAt: file, options: .forDeleting, error: &coordinationError) { url in
                removed = (try? FileManager.default.removeItem(at: url)) != nil
            }
            return coordinationError == nil && removed
        }.value
    }

    /// The same upload, allowing for times saved with fractions of a second before they were rounded.
    nonisolated static func same(_ remote: Date, _ last: Date?) -> Bool {
        guard let last else { return false }
        return abs(remote.timeIntervalSince(last)) < 1
    }

    private static func fileURL() async -> URL? {
        await Task.detached {
            guard let container = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else { return nil }
            let folder = container.appending(path: "Documents")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder.appending(path: "Leanr.json")
        }.value
    }

    /// The copy this device and iCloud last agreed on, so a merge can tell which side changed an item since.
    /// Saved with plain dates, unlike the iCloud copy, so times compare exactly with the data on this device.
    private static var baseURL: URL { URL.applicationSupportDirectory.appending(path: "MacroMenu/icloud-base.json") }
    private static func readBase() -> AppData? {
        guard let bytes = try? Data(contentsOf: baseURL), let decoded = try? JSONDecoder().decode(AppData.self, from: bytes) else { return nil }
        let base = decoded.droppingOutOfRangeDates()
        return base.isValid ? base : nil
    }
    private static func saveBase(_ data: AppData) {
        try? JSONEncoder().encode(data).write(to: baseURL, options: .atomic)
    }

    /// The iCloud copy exists but couldn't be read yet (usually still downloading).
    private struct NotDownloaded: Error {}

    /// Nil only when there's no iCloud copy at all.
    private static func read(_ url: URL) async throws -> Snapshot? {
        try await Task.detached {
            guard FileManager.default.fileExists(atPath: url.path) || FileManager.default.isUbiquitousItem(at: url) else { return nil }
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            var coordinationError: NSError?
            var result: Result<Snapshot?, Error> = .success(nil)
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result {
                    guard let bytes = try? Data(contentsOf: url) else { throw NotDownloaded() }
                    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
                    var snapshot = try decoder.decode(Snapshot.self, from: bytes)
                    snapshot.data = snapshot.data.droppingOutOfRangeDates()
                    return snapshot
                }
            }
            if let coordinationError { throw coordinationError }
            return try result.get()
        }.value
    }

    private static func write(_ snapshot: Snapshot, to url: URL) async throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let bytes = try encoder.encode(snapshot)
        try await Task.detached {
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
                do { try bytes.write(to: url, options: .atomic) } catch { writeError = error }
            }
            if let error = coordinationError ?? writeError { throw error }
        }.value
    }
}
