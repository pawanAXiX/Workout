#if os(iOS)
import CloudKit
import Foundation
import WorkoutCore

@MainActor
enum CloudBackup {
    private static let recordID = CKRecord.ID(recordName: "my-workout-v2")

    static var containerID: String? {
        guard NativeConfiguration.enabled else { return nil }
        return Bundle.main.object(forInfoDictionaryKey: "WorkoutCloudContainer") as? String
    }

    static func accountAvailable() async throws -> Bool {
        guard let containerID else { return false }
        return try await CKContainer(identifier: containerID).accountStatus() == .available
    }

    static func fetch() async throws -> TrainingLog? {
        guard let containerID else { return nil }
        let database = CKContainer(identifier: containerID).privateCloudDatabase
        do {
            return try decode(try await database.record(for: recordID))
        } catch let error as CKError where error.code == .unknownItem { return nil }
    }

    static func sync(_ local: TrainingLog) async throws -> TrainingLog {
        guard let containerID else { return local }
        let database = CKContainer(identifier: containerID).privateCloudDatabase
        for attempt in 0..<3 {
            let fetched: CKRecord?
            do {
                fetched = try await database.record(for: recordID)
            } catch let error as CKError where error.code == .unknownItem {
                fetched = nil
            }
            let record = fetched ?? CKRecord(recordType: "WorkoutBackup", recordID: recordID)
            var merged = try fetched.map { record in
                var remote = try decode(record)
                remote.metrics = []
                return local.mergingCloud(remote)
            } ?? local

            try merged.reconcileExerciseCatalog()
            guard merged.isValid else { throw CocoaError(.fileReadCorruptFile) }
            var snapshot = merged
            snapshot.discard()
            snapshot.suspendedWorkouts = nil
            for id in snapshot.states.keys { snapshot.states[id]?.suspendedRestDeadline = nil }
            snapshot.metrics = []
            snapshot.notificationEnabled = false
            snapshot.healthEnabled = false
            snapshot.healthSynced = []
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try JSONEncoder().encode(snapshot).write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            record["backup"] = CKAsset(fileURL: url)
            do {
                _ = try await database.save(record)
                return merged
            } catch let error as CKError where error.code == .serverRecordChanged && attempt < 2 {
                continue
            }
        }
        throw CKError(.serverRecordChanged)
    }

    static func delete() async throws {
        guard let containerID else { return }
        let database = CKContainer(identifier: containerID).privateCloudDatabase
        do { _ = try await database.deleteRecord(withID: recordID) }
        catch let error as CKError where error.code == .unknownItem { }
    }

    private static func decode(_ record: CKRecord) throws -> TrainingLog {
        guard let asset = record["backup"] as? CKAsset, let fileURL = asset.fileURL else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var log = try JSONDecoder().decode(TrainingLog.self, from: Data(contentsOf: fileURL))
        try log.reconcileExerciseCatalog()
        guard log.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return log
    }
}

extension WorkoutStore {
    @discardableResult
    func setCloudEnabled(_ enabled: Bool) async -> Bool {
        guard !cloudBusy else { error = "Wait for the current iCloud operation to finish."; return false }
        if !enabled {
            cloudEnabled = false
            cancelCloudSchedule()
            return true
        }
        cloudBusy = true
        do {
            let available = try await CloudBackup.accountAvailable()
            cloudBusy = false
            guard available else {
                recoveryIssue = .init(title: "iCloud unavailable", message: "Sign in to iCloud in iOS Settings and use a build with the CloudKit capability.", action: .settings)
                return false
            }
            cloudEnabled = true
            // iCloud sync stays enabled even if the first sync has to be retried.
            _ = await syncNow()
            return true
        } catch {
            cloudBusy = false
            self.error = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func syncNow() async -> Bool {
        guard cloudEnabled, !cloudBusy, CloudBackup.containerID != nil else { return false }
        cloudBusy = true
        defer { cloudBusy = false }
        do {
            let revision = log.record
            let uploaded = try await CloudBackup.sync(log)
            guard cloudEnabled else { return false }
            let changedDuringSync = revision != log.record
            guard applyCloud(log.mergingCloud(uploaded)) else { return false }
            cloudStatus = "Last synced \(Date.now.formatted(date: .abbreviated, time: .shortened))"
            if changedDuringSync { scheduleCloudSync() }
            return true
        } catch {
            cloudStatus = "Sync paused. Your local log is available."
            recoveryIssue = .init(title: "iCloud sync failed", message: "Your local workout log is still available. Try syncing again.", action: .retryCloudSync)
            return false
        }
    }

    func prepareICloudRestore() async throws -> TrainingLog {
        guard CloudBackup.containerID != nil else {
            throw FileFormatError.message("iCloud restore requires the natively signed build.")
        }
        guard !cloudBusy else { throw FileFormatError.message("Wait for the current iCloud operation to finish.") }
        cloudBusy = true
        defer { cloudBusy = false }
        guard var backup = try await CloudBackup.fetch() else {
            throw FileFormatError.message("There’s no My Workout backup in this iCloud account.")
        }
        backup.metrics = log.metrics
        backup.notificationEnabled = log.notificationEnabled
        backup.healthEnabled = log.healthEnabled
        backup.healthSynced = log.healthSynced
        return backup
    }

    @discardableResult
    func deleteCloudBackup(clearDevice: Bool) async -> Bool {
        guard !cloudBusy, CloudBackup.containerID != nil else { return false }
        cloudBusy = true
        defer { cloudBusy = false }
        do {
            try await CloudBackup.delete()
            cloudEnabled = false
            cancelCloudSchedule()
            cloudStatus = "Cloud backup removed."
            if clearDevice {
                return restore(TrainingLog(program: Program.builtIn.copy(named: Program.builtIn.name)))
            }
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
}
#endif
