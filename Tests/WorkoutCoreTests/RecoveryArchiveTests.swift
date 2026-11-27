import Foundation
import Testing
import WorkoutStorage

@Test func recoveryExportPreservesOriginalsAndSidecarsAndExcludesOtherFiles() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let source = root.appendingPathComponent("source")
    try files.createDirectory(at: source, withIntermediateDirectories: false)
    let originals = ["MyWorkout.sqlite": Data("corrupt original".utf8),
                     "MyWorkout.sqlite-wal": Data("committed sidecar".utf8),
                     "unrelated-secret.txt": Data("excluded".utf8)]
    for (name, bytes) in originals { try bytes.write(to: source.appendingPathComponent(name)) }
    let backup = source.appendingPathComponent("MyWorkout.sqlite.migration-backups")
    try files.createDirectory(at: backup, withIntermediateDirectories: false)
    try Data("original snapshot".utf8).write(to: backup.appendingPathComponent("before.sqlite"))
    let exported = try WorkoutRecoveryArchive.create(from: source, temporaryDirectory: root)
    for name in ["MyWorkout.sqlite", "MyWorkout.sqlite-wal"] {
        #expect(try Data(contentsOf: exported.appendingPathComponent(name)) == originals[name])
        #expect(try Data(contentsOf: source.appendingPathComponent(name)) == originals[name])
    }
    #expect(!files.fileExists(atPath: exported.appendingPathComponent("unrelated-secret.txt").path))
    #expect(try Data(contentsOf: exported.appendingPathComponent("MyWorkout.sqlite.migration-backups/before.sqlite")) == Data("original snapshot".utf8))
}

@Test func missingRecoveryFilesFailWithoutLeavingAnEmptyExport() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    #expect(throws: (any Error).self) { try WorkoutRecoveryArchive.create(from: root.appendingPathComponent("missing"), temporaryDirectory: root) }
    #expect(try files.contentsOfDirectory(atPath: root.path).isEmpty)
}
