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
            let merged = try fetched.map { record in
                var remote = try decode(record)
                remote.metrics = []
                return local.mergingCloud(remote)
            } ?? local

            var snapshot = merged
            snapshot.discard()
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
        let log = try JSONDecoder().decode(TrainingLog.self, from: Data(contentsOf: fileURL))
        guard log.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return log
    }
}

extension WorkoutStore {
    func setCloudEnabled(_ enabled: Bool) async {
        if enabled {
            do {
                guard try await CloudBackup.accountAvailable() else {
                    error = "Sign in to iCloud in iOS Settings and use a build with the CloudKit capability."
                    return
                }
                cloudEnabled = true
                await syncNow()
            } catch { self.error = error.localizedDescription }
        } else {
            cloudEnabled = false
            cancelCloudSchedule()
        }
    }

    func syncNow() async {
        guard cloudEnabled, !cloudBusy else { return }
        cloudBusy = true
        defer { cloudBusy = false }
        do {
            let revision = log.record
            let uploaded = try await CloudBackup.sync(log)
            guard cloudEnabled else { return }
            let changedDuringSync = revision != log.record
            let merged = log.mergingCloud(uploaded)
            applyCloud(merged)
            cloudStatus = "Last synced \(Date.now.formatted(date: .abbreviated, time: .shortened))"
            if changedDuringSync { scheduleCloudSync() }
        } catch {
            cloudStatus = "Sync paused. Your local log is available."
            self.error = "iCloud sync failed. \(error.localizedDescription)"
        }
    }

    func deleteCloudBackup(clearDevice: Bool) async {
        guard !cloudBusy else { return }
        cloudBusy = true
        defer { cloudBusy = false }
        do {
            try await CloudBackup.delete()
            await setCloudEnabled(false)
            cloudStatus = "Cloud backup removed."
            if clearDevice { restore(TrainingLog(program: Program.builtIn.copy(named: Program.builtIn.name))) }
        } catch { self.error = error.localizedDescription }
    }
}
#endif
