import Foundation
import Testing
import CSQLite
import WorkoutStorage

@discardableResult
private func migrationSQL(_ path: String, _ sql: String) throws -> String? {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
    defer { sqlite3_close(db) }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
    defer { sqlite3_finalize(statement) }
    let status = sqlite3_step(statement)
    guard status == SQLITE_ROW || status == SQLITE_DONE else { throw CocoaError(.fileWriteUnknown) }
    return status == SQLITE_ROW ? sqlite3_column_text(statement, 0).map { String(cString: $0) } : nil
}

private func migrationFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("migration-safety-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func seedMigrationDatabase(_ path: String, version: Int) throws {
    try migrationSQL(path, "CREATE TABLE records (key TEXT PRIMARY KEY,updated REAL NOT NULL,deleted INTEGER NOT NULL,payload BLOB NOT NULL)")
    try migrationSQL(path, "INSERT INTO records VALUES ('legacy',0,0,CAST('{\"sentinel\":42}' AS BLOB))")
    try migrationSQL(path, "PRAGMA user_version=\(version)")
}

private func recoveryCopies(_ path: String) throws -> [URL] {
    let folder = URL(fileURLWithPath: path + ".migration-backups", isDirectory: true)
    guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "sqlite" }
}

@Test @MainActor func migrationsPreserveOriginalSchemaAndRowsInRecoveryCopy() throws {
    for version in 0...2 {
        let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("Workout.sqlite").path
        try seedMigrationDatabase(path, version: version)
        let database = try SQLiteWorkoutDatabase(path: path)
        #expect(try database.read()["legacy"] != nil)
        let copies = try recoveryCopies(path)
        #expect(copies.count == 1)
        let copy = try #require(copies.first)
        #expect(try migrationSQL(copy.path, "PRAGMA integrity_check") == "ok")
        #expect(try migrationSQL(copy.path, "PRAGMA user_version") == String(version))
        #expect(try migrationSQL(copy.path, "SELECT CAST(payload AS TEXT) FROM records WHERE key='legacy'") == "{\"sentinel\":42}")
        #expect(try migrationSQL(copy.path, "SELECT count(*) FROM sqlite_master WHERE type='table'") == "1")
        try database.write([:], removing: [])
        #expect(try migrationSQL(path, "PRAGMA user_version") == "3")
        #expect(try migrationSQL(copy.path, "PRAGMA user_version") == String(version))
    }
}

@Test @MainActor func backupFailureLeavesLegacySchemaAndDataUntouched() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    try seedMigrationDatabase(path, version: 1)
    // A file where the backup directory must be simulates an unavailable destination,
    // including when the test process has root access and permissions cannot deny writes.
    try Data("occupied".utf8).write(to: URL(fileURLWithPath: path + ".migration-backups"))
    #expect(throws: (any Error).self) { try SQLiteWorkoutDatabase(path: path) }
    #expect(try migrationSQL(path, "PRAGMA user_version") == "1")
    #expect(try migrationSQL(path, "SELECT count(*) FROM sqlite_master WHERE type='table'") == "1")
    #expect(try migrationSQL(path, "SELECT count(*) FROM records WHERE key='legacy'") == "1")
}

@Test @MainActor func failedSchemaSetupRollsBackAllNewTablesAndKeepsRecoveryCopy() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    try seedMigrationDatabase(path, version: 1)
    // Existing incompatible table makes a later CREATE INDEX fail after earlier DDL.
    try migrationSQL(path, "CREATE TABLE nutrition_entries (id TEXT PRIMARY KEY)")
    #expect(throws: (any Error).self) { try SQLiteWorkoutDatabase(path: path) }
    #expect(try migrationSQL(path, "SELECT count(*) FROM sqlite_master WHERE type='table'") == "2")
    #expect(try migrationSQL(path, "PRAGMA user_version") == "1")
    #expect(try recoveryCopies(path).count == 1)
}

@Test @MainActor func freshAndCurrentDatabasesDoNotAccumulateRecoveryCopies() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    do { try SQLiteWorkoutDatabase(path: path).write([:], removing: []) }
    #expect(try recoveryCopies(path).isEmpty)
    _ = try SQLiteWorkoutDatabase(path: path)
    #expect(try recoveryCopies(path).isEmpty)
}

@Test @MainActor func newerAndCorruptDatabasesAreNotMutated() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    try seedMigrationDatabase(path, version: 99)
    let original = try Data(contentsOf: URL(fileURLWithPath: path))
    #expect(throws: (any Error).self) { try SQLiteWorkoutDatabase(path: path) }
    #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == original)
    let corrupt = folder.appendingPathComponent("Corrupt.sqlite")
    let bytes = Data("not a sqlite database".utf8); try bytes.write(to: corrupt)
    #expect(throws: (any Error).self) { try SQLiteWorkoutDatabase(path: corrupt.path) }
    #expect(try Data(contentsOf: corrupt) == bytes)
}

@Test @MainActor func recoveryCopyIncludesCommittedWALPagesWithoutChangingJournalMode() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    var writer: OpaquePointer?
    #expect(sqlite3_open(path, &writer) == SQLITE_OK)
    defer { sqlite3_close(writer) }
    #expect(sqlite3_exec(writer, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE records (key TEXT PRIMARY KEY,updated REAL NOT NULL,deleted INTEGER NOT NULL,payload BLOB NOT NULL); PRAGMA user_version=2; INSERT INTO records VALUES ('wal-only',0,0,CAST('{\"value\":91}' AS BLOB));", nil, nil, nil) == SQLITE_OK)
    #expect(FileManager.default.fileExists(atPath: path + "-wal"))
    let database = try SQLiteWorkoutDatabase(path: path)
    let copy = try #require(database.recoveryCopyURL)
    #expect(try migrationSQL(copy.path, "SELECT CAST(payload AS TEXT) FROM records WHERE key='wal-only'") == "{\"value\":91}")
    #expect(try migrationSQL(copy.path, "PRAGMA user_version") == "2")
    #expect(try migrationSQL(copy.path, "PRAGMA integrity_check") == "ok")
}

@Test @MainActor func failedRelationalMigrationRetainsLegacyRowsAndVersion() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    try seedMigrationDatabase(path, version: 1)
    let database = try SQLiteWorkoutDatabase(path: path)
    let before = try database.read()
    let invalid = WorkoutRow(updatedAt: .now, softDeleted: false, payload: Data("{}".utf8))
    #expect(throws: (any Error).self) { try database.write(["program:invalid": invalid], removing: []) }
    #expect(try database.read() == before)
    #expect(try migrationSQL(path, "PRAGMA user_version") == "1")
    #expect(try migrationSQL(path, "SELECT count(*) FROM programs") == "0")
    #expect(try recoveryCopies(path).count == 1)
}

@Test @MainActor func sameVersionSchemaRepairAlsoTakesRecoveryCopy() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    do { try SQLiteWorkoutDatabase(path: path).write([:], removing: []) }
    try migrationSQL(path, "ALTER TABLE nutrition_entries DROP COLUMN energy_kcal")
    let database = try SQLiteWorkoutDatabase(path: path)
    let copy = try #require(database.recoveryCopyURL)
    #expect(try migrationSQL(copy.path, "SELECT count(*) FROM pragma_table_info('nutrition_entries') WHERE name='energy_kcal'") == "0")
    #expect(try migrationSQL(path, "SELECT count(*) FROM pragma_table_info('nutrition_entries') WHERE name='energy_kcal'") == "1")
    #expect(try migrationSQL(copy.path, "PRAGMA user_version") == "3")
}

@Test @MainActor func missingCurrentSchemaTableIsRejectedWithoutSilentRecreation() throws {
    let folder = try migrationFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("Workout.sqlite").path
    do { try SQLiteWorkoutDatabase(path: path).write([:], removing: []) }
    try migrationSQL(path, "DROP TABLE nutrition_entries")
    let before = try Data(contentsOf: URL(fileURLWithPath: path))
    #expect(throws: (any Error).self) { try SQLiteWorkoutDatabase(path: path) }
    #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == before)
    #expect(try migrationSQL(path, "SELECT count(*) FROM sqlite_master WHERE name='nutrition_entries'") == "0")
}
