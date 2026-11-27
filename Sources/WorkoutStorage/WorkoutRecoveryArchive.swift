import Foundation

/// Export originals for recovery while the app's database is closed. This is a
/// diagnostic bundle, not a validated JSON backup and never an automatic restore.
package enum WorkoutRecoveryArchive {
    package static func create(from source: URL, temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let files = FileManager.default
        let destination = temporaryDirectory.appendingPathComponent("My Workout Recovery-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: destination, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        var complete = false
        defer { if !complete { try? files.removeItem(at: destination) } }
        // Fixed allowlist: never include preferences, caches, Keychain or unrelated files.
        let names = ["MyWorkout.sqlite", "MyWorkout.sqlite-wal", "MyWorkout.sqlite-shm",
                     "MyWorkout.store", "MyWorkout.store-wal", "MyWorkout.store-shm",
                     "MyWorkout.sqlite.migration-backups"]
        var copied = 0
        for name in names {
            let original = source.appendingPathComponent(name)
            guard files.fileExists(atPath: original.path) else { continue }
            try files.copyItem(at: original, to: destination.appendingPathComponent(name))
            copied += 1
        }
        guard copied > 0 else { throw CocoaError(.fileNoSuchFile) }
        let note = """
        My Workout recovery files

        These are copies of the original local database files and any pre-upgrade
        recovery copies. WAL/SHM sidecars belong with their matching database.
        The app did not delete, repair or replace the originals. These files may
        be corrupt or need a different app version; this is not a JSON backup.
        They contain personal workout/nutrition/chat data. Share only with a
        destination you trust. Provider secrets in protected storage are excluded.
        """
        try Data(note.utf8).write(to: destination.appendingPathComponent("READ ME.txt"), options: .atomic)
        complete = true
        return destination
    }
}
