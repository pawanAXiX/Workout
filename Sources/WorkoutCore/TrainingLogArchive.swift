import Foundation

/// Pure domain record codec shared by local persistence, recovery tests and benchmarks.
/// Platform credentials and local Coach workspace are deliberately outside this archive.
package struct TrainingLogRecord: Sendable {
    package let record: Record
    package let payload: Data
}

package enum TrainingLogArchive {
    package static func encode(_ data: TrainingLog) throws -> [String: TrainingLogRecord] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var saved: [String: TrainingLogRecord] = [:]

        func row<T: Encodable>(_ key: String, _ record: Record, _ value: T) throws {
            guard saved[key] == nil else { throw CocoaError(.fileWriteInvalidFileName) }
            saved[key] = TrainingLogRecord(record: record, payload: try encoder.encode(value))
        }

        try row("index", data.record, StoreIndex(data))
        for definition in data.exerciseDefinitions ?? [] { try row("exercise:\(definition.id)", definition.record, definition) }
        for program in data.programs { try row("program:\(program.id)", program.record, program) }
        for (id, state) in data.states { try row("state:\(id)", state.record, state) }
        for entry in data.history { try row("workout:\(entry.id)", entry.record, entry) }
        for entry in data.unfinishedWorkouts { try row("workout:\(entry.id)",entry.record,entry) }
        for metric in data.metrics { try row("metric:\(metric.id)", metric.record, metric) }

        return saved
    }

    package static func decode(_ records: [String: Data]) throws -> TrainingLog {
        func decode<T: Decodable>(_ key: String) throws -> T {
            guard let row = records[key] else { throw CocoaError(.fileReadCorruptFile) }
            return try JSONDecoder().decode(T.self, from: row)
        }

        let index: StoreIndex = try decode("index")
        let references = [index.programs, index.states, index.history, index.metrics,
                          index.suspended ?? [], index.exerciseIDs ?? []]
        guard references.allSatisfy({ Set($0).count == $0.count }),
              Set(index.history).isDisjoint(with: index.suspended ?? []),
              index.active.map({ !index.history.contains($0) && !(index.suspended ?? []).contains($0) }) ?? true else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let programs: [Program] = try index.programs.map { try decode("program:\($0)") }
        guard let first = programs.first else { throw CocoaError(.fileReadCorruptFile) }
        var loaded = TrainingLog(program: first)
        loaded.exerciseDefinitions = try index.exerciseIDs.map { try $0.map { try decode("exercise:\($0)") as ExerciseDefinition } }
        loaded.workoutVideos = index.workoutVideos
        loaded.dayPlanOverrides = index.dayPlanOverrides
        loaded.nutrientDefinitions = index.nutrientDefinitions
        loaded.nutritionEntries = index.nutritionEntries
        loaded.dailyCalorieTarget = index.dailyCalorieTarget
        loaded.aiProviders = index.aiProviders
        loaded.coachPrivacy = index.coachPrivacy
        loaded.coachReferences = index.coachReferences
        loaded.settings = index.settings
        loaded.formatVersion = index.version
        loaded.record = index.record
        loaded.programs = programs
        loaded.states = [:]
        for id in index.states {
            let state: ProgramState = try decode("state:\(id)")
            loaded.states[id] = state
        }
        loaded.selectedProgramID = index.selected
        loaded.history = try index.history.map { try decode("workout:\($0)") }
        loaded.active = try index.active.map { try decode("workout:\($0)") }
        loaded.suspendedWorkouts = try index.suspended.map { try $0.map { try decode("workout:\($0)") as WorkoutEntry } }
        loaded.restDeadline = index.restDeadline
        loaded.metrics = try index.metrics.map { try decode("metric:\($0)") }
        loaded.notificationEnabled = index.notifications
        loaded.healthEnabled = index.health
        loaded.healthSynced = index.healthSynced
        guard zip(index.programs, loaded.programs).allSatisfy({ $0 == $1.id }),
              zip(index.history, loaded.history).allSatisfy({ $0 == $1.id }),
              zip(index.metrics, loaded.metrics).allSatisfy({ $0 == $1.id }),
              zip(index.exerciseIDs ?? [], loaded.exerciseDefinitions ?? []).allSatisfy({ $0 == $1.id }),
              zip(index.suspended ?? [], loaded.suspendedWorkouts ?? []).allSatisfy({ $0 == $1.id }),
              index.active == loaded.active?.id else { throw CocoaError(.fileReadCorruptFile) }
        try loaded.reconcileExerciseCatalog()
        guard loaded.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return loaded
    }

}

private struct StoreIndex: Codable {
    var exerciseIDs: [UUID]?
    var workoutVideos: [String: WorkoutVideo]?
    var dayPlanOverrides: [DayPlanOverride]?
    var nutrientDefinitions: [NutrientDefinition]?
    var nutritionEntries: [NutritionEntry]?
    var dailyCalorieTarget: Int?
    var aiProviders: [AIProvider]?
    var coachPrivacy: CoachPrivacy?
    var coachReferences: [CoachReference]?
    var settings: ProjectionSettings?
    var version: Int
    var record: Record
    var programs: [UUID]
    var states: [UUID]
    var selected: UUID
    var history: [UUID]
    var active: UUID?
    var suspended: [UUID]?
    var restDeadline: Date?
    var metrics: [UUID]
    var notifications: Bool
    var health: Bool
    var healthSynced: Set<UUID>

    init(_ log: TrainingLog) {
        exerciseIDs = log.exerciseDefinitions?.map(\.id)
        workoutVideos = log.workoutVideos
        dayPlanOverrides = log.dayPlanOverrides
        nutrientDefinitions = log.nutrientDefinitions
        nutritionEntries = log.nutritionEntries
        dailyCalorieTarget = log.dailyCalorieTarget
        aiProviders = log.aiProviders
        coachPrivacy = log.coachPrivacy
        coachReferences = log.coachReferences
        settings = log.settings
        version = log.formatVersion
        record = log.record
        programs = log.programs.map(\.id)
        states = Array(log.states.keys).sorted { $0.uuidString < $1.uuidString }
        selected = log.selectedProgramID
        history = log.history.map(\.id)
        active = log.active?.id
        suspended = log.suspendedWorkouts?.map(\.id)
        restDeadline = log.restDeadline
        metrics = log.metrics.map(\.id)
        notifications = log.notificationEnabled
        health = log.healthEnabled
        healthSynced = log.healthSynced
    }
}

