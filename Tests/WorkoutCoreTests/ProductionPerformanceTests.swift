#if DEBUG
import Foundation
import Testing
import WorkoutStorage
@testable import WorkoutCore

/// Host benchmark: real codec/SQLite/domain work, not a rendered scrolling or
/// device launch measurement. Failures are retained; no production data is read.
@Test @MainActor func threeYearStorageAndCalculationBenchmark() throws {
    let output = ProcessInfo.processInfo.environment["MYWORKOUT_BENCHMARK_OUTPUT"]
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 1_795_435_200)
    var log = try QualityFixture.threeYears.make(now: now, calendar: calendar).log
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("workout-benchmark-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let database = try SQLiteWorkoutDatabase(path: root.appendingPathComponent("Benchmark.sqlite").path)
    let clock = ContinuousClock()
    func milliseconds(_ start: ContinuousClock.Instant) -> Double {
        let parts = start.duration(to: clock.now).components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }
    func rows(_ source: TrainingLog) throws -> [String: WorkoutRow] {
        try TrainingLogArchive.encode(source).mapValues {
            WorkoutRow(updatedAt: $0.record.updatedAt, softDeleted: $0.record.isDeleted, payload: $0.payload)
        }
    }
    let firstRows = try rows(log)
    var start = clock.now
    try database.write(firstRows, removing: [])
    let initialWrite = milliseconds(start)
    start = clock.now
    let loadedRows = try database.read()
    let loaded = try TrainingLogArchive.decode(loadedRows.mapValues(\.payload))
    let readDecode = milliseconds(start)
    #expect(loaded.history.count == 548 && loaded.nutritionEntries?.count == 1095)
    log.advance(on: now, calendar: calendar)
    let exercise = try #require(log.active?.session.exercises.first)
    log.record(.init(reps: 10, weight: 40), for: exercise.id, at: now)
    start = clock.now
    #expect(log.isValid)
    let encoded = try rows(log)
    let changes = encoded.filter { firstRows[$0.key] != $0.value }
    let removed = Set(firstRows.keys).subtracting(encoded.keys)
    let validateEncodeDiff = milliseconds(start)
    start = clock.now
    try database.write(changes, removing: removed)
    let incrementalWrite = milliseconds(start)
    #expect(changes.keys.filter { $0.hasPrefix("workout:") }.count == 1)
    start = clock.now
    let weekly = InsightsCalculator.volumePerWeek(log.visibleHistory, calendar: calendar)
    let progress = InsightsCalculator.exerciseProgress(log.visibleHistory, exerciseName: exercise.name, exerciseID: exercise.exerciseID)
    let chartCalculation = milliseconds(start)
    #expect(!weekly.isEmpty && !progress.isEmpty)
    start = clock.now
    let export = try WorkoutFiles.json(log)
    let exportJSON = milliseconds(start)
    #expect(!export.isEmpty)
    let report: [String: Any] = [
        "scope": "Linux debug codec/SQLite/domain benchmark; no device launch or rendered scrolling",
        "workouts": loaded.history.count, "nutritionEntries": loaded.nutritionEntries?.count ?? 0,
        "workingSets": loaded.history.reduce(0) { $0 + $1.setCount },
        "initialWriteMS": initialWrite, "readAndDecodeMS": readDecode,
        "validateEncodeDiffMS": validateEncodeDiff, "incrementalWriteMS": incrementalWrite,
        "chartCalculationMS": chartCalculation, "fullJSONExportMS": exportJSON,
        "changedRecordCount": changes.count, "changedWorkoutCount": 1,
        "historicalWorkoutRowsRewritten": 0, "devicePerformanceVerified": false]
    if let output {
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: output), options: .atomic)
    }
    // Broad host regression ceilings. UI responsiveness has a stricter target in
    // ARCHITECTURE.md and remains open until synchronous encoding is removed.
    #expect(readDecode < 5000 && validateEncodeDiff < 5000 && incrementalWrite < 2000)
    #expect(chartCalculation < 1000 && exportJSON < 5000)
}
#endif
