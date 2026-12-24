import Foundation

package struct Record: Codable, Hashable, Sendable {
    package var id = UUID()
    package var updatedAt = Date()
    package var isDeleted = false

    package init(id: UUID = UUID()) { self.id = id }
    package mutating func touch(_ date: Date = .now) { updatedAt = date }
}

package enum Muscle: String, Codable, CaseIterable, Identifiable, Sendable {
    case chest = "Chest", back = "Back", shoulders = "Shoulders"
    case biceps = "Biceps", triceps = "Triceps", quads = "Quads"
    case hamstrings = "Hamstrings", glutes = "Glutes", calves = "Calves", core = "Core"
    package var id: Self { self }
}

package enum ExerciseCategory: String, Codable, CaseIterable, Sendable {
    case compound = "Compound", isolation = "Isolation"
    package var restSeconds: Int { self == .compound ? 150 : 75 }
}

package struct Exercise: Codable, Identifiable, Sendable {
    package var record = Record()
    package var definitionID: UUID?
    package var name: String
    package var sets: Int
    package var low: Int
    package var high: Int
    package var restSeconds: Int
    package var perLeg: Bool
    package var category: ExerciseCategory
    package var muscles: [Muscle]
    package var aliases: Set<String> = []
    package var isOptional: Bool?
    package var isExtra: Bool?
    package var recommendedReps: Int?
    package var note: String?
    package var automaticRest: Bool?
    /// A placement-specific machine stack uses 5 kg steps; older records default to 2.5 kg.
    package var machineWeightIncrement: Bool?
    package var supersetID: UUID?
    package var setDefaults: WorkoutSetDefaults?
    package var suggestionReps: Int?
    package var suggestionWeightKg: Double?
    package var aiSuggestion: AISetSuggestion?

    package var id: String { record.id.uuidString }
    package var hasValidPrescription: Bool {
        (1...30).contains(sets) && (1...999).contains(low) && (low...999).contains(high)
            && (note?.count ?? 0) <= 2000 && (15...900).contains(restSeconds) && (recommendedReps.map { (1...999).contains($0) } ?? true) && setDefaults?.isValid != false && (suggestionReps.map { (1...999).contains($0) } ?? true) && (suggestionWeightKg.map { $0.isFinite && (0...10_000).contains($0) } ?? true) && aiSuggestion?.isValid != false
    }

    package var target: String { "\(sets) × \(low)–\(high)\(perLeg ? " each leg" : "")" }
    package var weightIncrementKg: Double { machineWeightIncrement == true ? 5 : 2.5 }
    package var keys: Set<String> { aliases.union([Self.key(name)]) }

    package static func key(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    package init(_ name: String, _ sets: Int, _ low: Int, _ high: Int,
                 compound: Bool = false, perLeg: Bool = false, muscles: [Muscle] = []) {
        self.name = name
        self.sets = sets
        self.low = low
        self.high = high
        category = compound ? .compound : .isolation
        restSeconds = category.restSeconds
        self.perLeg = perLeg
        self.muscles = muscles
    }

    package func replacingLift(with option: Exercise) -> Exercise {
        var result = self
        result.aliases = keys.union(option.keys)
        result.note = option.note
        result.automaticRest = option.automaticRest
        result.name = option.name
        result.definitionID = option.exerciseID
        if exerciseID != option.exerciseID || Exercise.key(name) != Exercise.key(option.name) {
            result.machineWeightIncrement = option.machineWeightIncrement
            result.suggestionReps = option.suggestionReps
            result.suggestionWeightKg = option.suggestionWeightKg
            result.setDefaults = option.setDefaults
            result.recommendedReps = option.recommendedReps
        }
        if exerciseID != option.exerciseID || Exercise.key(name) != Exercise.key(option.name) {
            result.aiSuggestion = nil
        }
        let usedDefaultRest = restSeconds == category.restSeconds
        result.category = option.category
        result.muscles = option.muscles.isEmpty ? muscles : option.muscles
        result.perLeg = option.perLeg
        if usedDefaultRest { result.restSeconds = option.category.restSeconds }
        result.record.touch()
        return result
    }
}

package enum Variant: String, Codable, CaseIterable, Sendable {
    case standard = "Standard", heavy = "A · Heavy", volume = "B · Volume"
}

package struct TrainingSession: Codable, Identifiable, Sendable {
    package var record = Record()
    package var templateRecord = Record()
    package var name: String
    package var focus: String
    package var symbol: String
    package var exercises: [Exercise]
    package var note: String?
    package var isRest: Bool
    package var variant: Variant
    package var setDefaults: WorkoutSetDefaults?
    package var recoveryDefaults: WorkoutRecoveryDefaults?

    package var id: UUID { record.id }
    package var setCount: Int { exercises.filter { $0.isOptional != true }.reduce(0) { $0 + $1.sets } }

    package init(id step: Int = 0, name: String, focus: String, symbol: String = "dumbbell",
                 exercises: [Exercise], note: String? = nil, isRest: Bool? = nil) {
        self.name = name
        self.focus = focus
        self.symbol = symbol
        self.exercises = exercises
        self.note = note
        self.isRest = isRest ?? exercises.isEmpty
        variant = [0, 1, 2].contains(step) ? .heavy : ([6, 7].contains(step) ? .volume : .standard)
    }
}

package struct Program: Codable, Identifiable, Sendable {
    package var record = Record()
    package var name: String
    package var closedDays: Set<Int> = [7]
    package var skipRestAfterClosedDay = true
    package var deloadEveryWeeks = 7
    package var isBuiltIn = false
    package var isLocked: Bool?
    package var planRevision: Int?
    package var steps: [TrainingSession]

    package var id: UUID { record.id }

    package init(name: String, steps: [TrainingSession]) {
        self.name = name
        self.steps = steps
    }

    package static var builtIn: Program {
        var program = Program(name: "Strength & Size", steps: TrainingPlan.sessions)
        program.record = Record(id: UUID(uuidString: "4f7877aa-505d-421e-995f-f91bd8cbc870")!)
        program.record.updatedAt = .distantPast
        program.isBuiltIn = true
        program.planRevision = TrainingPlan.revision
        return program
    }

    package var isValid: Bool {
        let lifts = steps.flatMap(\.exercises)
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (1...60).contains(steps.count) && steps.contains { !$0.isRest }
            && Set(steps.map(\.id)).count == steps.count
            && Set(lifts.map(\.id)).count == lifts.count
            && closedDays.isSubset(of: Set(1...7)) && closedDays.count < 7
            && (6...8).contains(deloadEveryWeeks)
            && steps.allSatisfy {
                !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && $0.setDefaults?.isValid != false && $0.recoveryDefaults?.isValid != false
                    && ($0.isRest ? $0.exercises.isEmpty : (1...40).contains($0.exercises.count))
            }
            && lifts.allSatisfy {
                !Exercise.key($0.name).isEmpty && $0.hasValidPrescription
            }
    }

    package func copy(named name: String) -> Program {
        var copy = self
        copy.record = Record()
        copy.name = name
        copy.isBuiltIn = false
        copy.isLocked = false
        copy.planRevision = nil
        for index in copy.steps.indices {
            copy.steps[index].record = Record()
            copy.steps[index].templateRecord = Record()
            var supersets: [UUID: UUID] = [:]
            for lift in copy.steps[index].exercises.indices {
                copy.steps[index].exercises[lift].record = Record()
                // Predictions belong to the original program, placement and workout.
                copy.steps[index].exercises[lift].aiSuggestion = nil
                if let group = copy.steps[index].exercises[lift].supersetID {
                    let newGroup = supersets[group] ?? UUID()
                    supersets[group] = newGroup
                    copy.steps[index].exercises[lift].supersetID = newGroup
                }
            }
        }
        return copy
    }
}
