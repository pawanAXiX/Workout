#if os(iOS)
import Foundation
#if WORKOUT_NATIVE
import SwiftData
#else
import SQLite3
#endif

struct WorkoutRow: Equatable {
    let updatedAt: Date
    let softDeleted: Bool
    let payload: Data
}

@MainActor
protocol WorkoutDatabase {
    func read() throws -> [String: WorkoutRow]
    func write(_ changes: [String: WorkoutRow], removing: Set<String>) throws
}

@MainActor
func openWorkoutDatabase() throws -> any WorkoutDatabase {
    #if WORKOUT_NATIVE
    try SwiftDataWorkoutDatabase()
    #else
    try SQLiteWorkoutDatabase()
    #endif
}

private func workoutDatabaseLocation(_ name: String) throws -> URL {
    let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
    var folder = root.appendingPathComponent("My Workout", isDirectory: true)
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

#else
@MainActor
private final class SQLiteWorkoutDatabase: WorkoutDatabase {
    private let handle: Handle
    private var db: OpaquePointer { handle.db }
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() throws {
        let file = try workoutDatabaseLocation("MyWorkout.sqlite")
        var pointer: OpaquePointer?
        let code = sqlite3_open_v2(file.path, &pointer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard code == SQLITE_OK, let pointer else {
            if let pointer { sqlite3_close(pointer) }
            throw CocoaError(.fileReadNoPermission)
        }
        handle = Handle(db: pointer)
        sqlite3_busy_timeout(db, 3000)
        try run("CREATE TABLE IF NOT EXISTS records (key TEXT PRIMARY KEY, updated REAL NOT NULL, deleted INTEGER NOT NULL, payload BLOB NOT NULL)")
    }

    func read() throws -> [String: WorkoutRow] {
        try statement("SELECT key, updated, deleted, payload FROM records") { statement in
            var rows: [String: WorkoutRow] = [:]
            var code = sqlite3_step(statement)
            while code == SQLITE_ROW {
                guard let key = sqlite3_column_text(statement, 0),
                      let data = sqlite3_column_blob(statement, 3) else { throw CocoaError(.fileReadCorruptFile) }
                rows[String(cString: key)] = WorkoutRow(
                    updatedAt: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 1)),
                    softDeleted: sqlite3_column_int(statement, 2) != 0,
                    payload: Data(bytes: data, count: Int(sqlite3_column_bytes(statement, 3))))
                code = sqlite3_step(statement)
            }
            try check(code, expected: SQLITE_DONE)
            return rows
        }
    }

    func write(_ changes: [String: WorkoutRow], removing: Set<String>) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try statement("INSERT INTO records VALUES (?, ?, ?, ?) ON CONFLICT(key) DO UPDATE SET updated=excluded.updated, deleted=excluded.deleted, payload=excluded.payload") { statement in
                for (key, row) in changes {
                    try check(sqlite3_bind_text(statement, 1, key, -1, transient))
                    try check(sqlite3_bind_double(statement, 2, row.updatedAt.timeIntervalSinceReferenceDate))
                    try check(sqlite3_bind_int(statement, 3, row.softDeleted ? 1 : 0))
                    try check(row.payload.withUnsafeBytes {
                        sqlite3_bind_blob(statement, 4, $0.baseAddress, Int32($0.count), transient)
                    })
                    try check(sqlite3_step(statement), expected: SQLITE_DONE)
                    try check(sqlite3_reset(statement))
                }
            }
            try statement("DELETE FROM records WHERE key = ?") { statement in
                for key in removing {
                    try check(sqlite3_bind_text(statement, 1, key, -1, transient))
                    try check(sqlite3_step(statement), expected: SQLITE_DONE)
                    try check(sqlite3_reset(statement))
                }
            }
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    private func statement<R>(_ sql: String, body: (OpaquePointer) throws -> R) throws -> R {
        var prepared: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &prepared, nil))
        guard let prepared else { throw CocoaError(.fileReadCorruptFile) }
        defer { sqlite3_finalize(prepared) }
        return try body(prepared)
    }

    private func run(_ sql: String) throws { try check(sqlite3_exec(db, sql, nil, nil, nil)) }

    private func check(_ code: Int32, expected: Int32 = SQLITE_OK) throws {
        guard code == expected else {
            throw NSError(domain: "SQLite", code: Int(code),
                          userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }

    private final class Handle {
        let db: OpaquePointer
        init(db: OpaquePointer) { self.db = db }
        deinit { sqlite3_close(db) }
    }
}
#endif
#endif
