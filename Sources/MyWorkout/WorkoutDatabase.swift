#if os(iOS)
import Foundation
#if WORKOUT_NATIVE
import SwiftData
#endif

import WorkoutStorage

@MainActor
func openWorkoutDatabase() throws -> any WorkoutDatabase {
    #if WORKOUT_TEST
    guard Bundle.main.bundleIdentifier == "com.myworkout.traininglog.test" else {
        throw CocoaError(.fileReadNoPermission)
    }
    #endif
    let url = try workoutDatabaseLocation("MyWorkout.sqlite")
    let database = try SQLiteWorkoutDatabase(path: url.path)
    #if WORKOUT_NATIVE
    if try database.read()["index"] == nil {
        let legacyURL = try workoutDatabaseLocation("MyWorkout.store")
        if FileManager.default.fileExists(atPath: legacyURL.path) {
            let legacy = try SwiftDataWorkoutDatabase()
            // Old rows are read by the app and converted to catalog references
            // before the first relational write.
            return MigratingWorkoutDatabase(legacy: legacy, destination: database)
        }
    }
    #endif
    return database
}

@MainActor
private func workoutDatabaseLocation(_ name: String) throws -> URL {
    let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
    var folder = root.appendingPathComponent(WorkoutPreferences.dataFolder, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? folder.setResourceValues(values)
    return folder.appendingPathComponent(name)
}

#if WORKOUT_NATIVE
@Model
final class StoredWorkoutRecord {
    @Attribute(.unique) var key: String
    var updatedAt: Date
    var softDeleted: Bool
    var payload: Data
    init(key: String, row: WorkoutRow) {
        self.key = key
        updatedAt = row.updatedAt
        softDeleted = row.softDeleted
        payload = row.payload
    }
}

@MainActor
private final class SwiftDataWorkoutDatabase: WorkoutDatabase {
    private let container: ModelContainer
    private var records: [String: StoredWorkoutRecord] = [:]

    init() throws {
        let url = try workoutDatabaseLocation("MyWorkout.store")
        container = try ModelContainer(for: StoredWorkoutRecord.self,
                                       configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        let rows = try container.mainContext.fetch(FetchDescriptor<StoredWorkoutRecord>())
        records = Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0) })
    }

    func read() throws -> [String: WorkoutRow] {
        records.mapValues { WorkoutRow(updatedAt: $0.updatedAt, softDeleted: $0.softDeleted, payload: $0.payload) }
    }

    func write(_ changes: [String: WorkoutRow], removing: Set<String>) throws {
        let context = container.mainContext
        var next = records
        do {
            for (key, row) in changes {
                if let stored = records[key] {
                    stored.updatedAt = row.updatedAt
                    stored.softDeleted = row.softDeleted
                    stored.payload = row.payload
                } else {
                    let stored = StoredWorkoutRecord(key: key, row: row)
                    context.insert(stored)
                    next[key] = stored
                }
            }
            for key in removing {
                if let stored = next.removeValue(forKey: key) { context.delete(stored) }
            }
            try context.save()
            records = next
        } catch {
            context.rollback()
            throw error
        }
    }
}

@MainActor
private final class MigratingWorkoutDatabase: WorkoutDatabase {
    let legacy: SwiftDataWorkoutDatabase
    let destination: SQLiteWorkoutDatabase
    init(legacy: SwiftDataWorkoutDatabase, destination: SQLiteWorkoutDatabase) {
        self.legacy = legacy
        self.destination = destination
    }
    private var migrated = false
    func read() throws -> [String: WorkoutRow] { try migrated ? destination.read() : legacy.read() }
    func write(_ changes: [String: WorkoutRow], removing: Set<String>) throws {
        if migrated {
            try destination.write(changes, removing: removing)
        } else {
            var complete = try legacy.read()
            for key in removing { complete.removeValue(forKey: key) }
            complete.merge(changes) { _, new in new }
            try destination.write(complete, removing: [])
            migrated = true
        }
    }
}
#endif
#endif
