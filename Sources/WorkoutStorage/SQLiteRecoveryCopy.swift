import Foundation
import CSQLite

/// A consistent SQLite snapshot, including committed WAL pages. Never copy only
/// the main file of a live WAL database, and never overwrite an earlier snapshot.
@MainActor
package enum SQLiteRecoveryCopy {
    package static func directory(for path: String) -> URL {
        URL(fileURLWithPath: path + ".migration-backups", isDirectory: true)
    }

    static func create(source: OpaquePointer, path: String, version: Int) throws -> URL {
        let files = FileManager.default
        let folder = directory(for: path)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            let destination = folder.appendingPathComponent("before-v\(version)-" + UUID().uuidString + ".sqlite")
            let partial = folder.appendingPathComponent(UUID().uuidString + ".partial")
            var completed = false
            defer {
                if !completed {
                    // Only remove the uniquely named partial files created by this attempt.
                    for suffix in ["", "-journal", "-wal", "-shm"] {
                        try? files.removeItem(atPath: partial.path + suffix)
                    }
                }
            }
            // Reserve a private file before SQLite opens it; the parent is private too.
            guard files.createFile(atPath: partial.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            #if os(iOS)
            try files.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: partial.path)
            #endif
            try copy(source: source, to: partial)
            try files.moveItem(at: partial, to: destination)
            completed = true
            return destination
        } catch {
            throw StorageRecoveryError.backupUnavailable
        }
    }

    private static func copy(source: OpaquePointer, to url: URL) throws {
        var pointer: OpaquePointer?
        let opened = sqlite3_open_v2(url.path, &pointer, SQLITE_OPEN_READWRITE, nil)
        guard opened == SQLITE_OK, let pointer else {
            if let pointer { sqlite3_close(pointer) }
            throw CocoaError(.fileWriteUnknown)
        }
        defer { sqlite3_close(pointer) }
        sqlite3_busy_timeout(pointer, 3000)
        guard let backup = sqlite3_backup_init(pointer, "main", source, "main") else {
            throw CocoaError(.fileWriteUnknown)
        }
        let stepped = sqlite3_backup_step(backup, -1)
        let finished = sqlite3_backup_finish(backup)
        guard stepped == SQLITE_DONE, finished == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(pointer, "PRAGMA integrity_check", -1, &statement, nil) == SQLITE_OK,
              let statement else { throw CocoaError(.fileReadCorruptFile) }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let text = sqlite3_column_text(statement, 0), String(cString: text) == "ok",
              sqlite3_step(statement) == SQLITE_DONE else { throw CocoaError(.fileReadCorruptFile) }
    }
}

package enum StorageRecoveryError: LocalizedError {
    case backupUnavailable
    package var errorDescription: String? {
        "A recovery copy could not be saved, so your database was not upgraded. Free some device storage and reopen the app. Your existing database has been kept."
    }
}
