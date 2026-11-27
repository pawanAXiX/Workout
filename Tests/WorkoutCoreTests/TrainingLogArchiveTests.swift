import Foundation
import Testing
@testable import WorkoutCore

@Test func storeArchiveRoundTripsAllSyntheticStatesWithoutChangingSnapshots() throws {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 1_795_435_200)
    for fixture in QualityFixture.allCases {
        let original = try fixture.make(now: now, calendar: calendar).log
        let encoded = try TrainingLogArchive.encode(original)
        let restored = try TrainingLogArchive.decode(encoded.mapValues(\.payload))
        #expect(restored.isValid)
        #expect(try canonicalArchiveJSON(restored) == canonicalArchiveJSON(original))
        for entry in original.history {
            let record = try #require(encoded["workout:\(entry.id)"])
            #expect(record.record == entry.record)
        }
    }
}

@Test func storeArchiveRejectsDuplicateMissingAndMismatchedRecordReferences() throws {
    var log = TrainingLog(); try log.reconcileExerciseCatalog()
    let baseline = try TrainingLogArchive.encode(log).mapValues(\.payload)
    let indexData = try #require(baseline["index"])
    let index = try #require(JSONSerialization.jsonObject(with: indexData) as? [String: Any])
    for key in ["programs", "states"] {
        var invalid = index
        let ids = try #require(invalid[key] as? [String])
        invalid[key] = ids + ids
        var records = baseline; records["index"] = try JSONSerialization.data(withJSONObject: invalid)
        #expect(throws: (any Error).self) { try TrainingLogArchive.decode(records) }
    }
    var missing = baseline; missing.removeValue(forKey: "state:\(log.program.id)")
    #expect(throws: (any Error).self) { try TrainingLogArchive.decode(missing) }
    var mismatched = baseline
    var other = log.program; other.record = Record()
    mismatched["program:\(log.program.id)"] = try WorkoutFiles.json(other)
    #expect(throws: (any Error).self) { try TrainingLogArchive.decode(mismatched) }
}

@Test func storeArchivePreservesLegacyBackupAndLocalMetadataBoundaries() throws {
    let url = try testFixtureURL("backup-v3.0.json")
    var log = try JSONDecoder().decode(TrainingLog.self, from: Data(contentsOf: url)); try log.reconcileExerciseCatalog()
    let encoded = try TrainingLogArchive.encode(log)
    #expect(encoded["coach-local"] == nil)
    #expect(encoded.values.allSatisfy { !$0.payload.isEmpty })
    let restored = try TrainingLogArchive.decode(encoded.mapValues(\.payload))
    #expect(try canonicalArchiveJSON(restored) == canonicalArchiveJSON(log))
}

/// UUID-keyed dictionaries encode as alternating key/value arrays. Their order
/// is unspecified; normalize only that dictionary, retaining every field/value.
private func canonicalArchiveJSON(_ log: TrainingLog) throws -> Data {
    var value = try #require(JSONSerialization.jsonObject(with: WorkoutFiles.json(log)) as? [String: Any])
    if let pairs = value["states"] as? [Any] {
        #expect(pairs.count.isMultiple(of: 2))
        var states: [String: Any] = [:]
        for offset in stride(from: 0, to: pairs.count, by: 2) {
            let key = try #require(pairs[offset] as? String)
            #expect(states[key] == nil)
            states[key] = pairs[offset + 1]
        }
        value["states"] = states
    }
    return try JSONSerialization.data(withJSONObject: value, options: .sortedKeys)
}
