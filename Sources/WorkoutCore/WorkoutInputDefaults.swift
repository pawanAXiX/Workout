import Foundation

package struct WorkoutSetDefaults: Codable, Equatable, Sendable {
    package var weightKg: Double?
    package var reps: Int?
    package var rir: Int?
    package var goodForm: Bool?
    package var warmup: Bool?

    package init(weightKg: Double? = nil, reps: Int? = nil, rir: Int? = nil, goodForm: Bool? = nil, warmup: Bool? = nil) {
        self.weightKg = weightKg
        self.reps = reps
        self.rir = rir
        self.goodForm = goodForm
        self.warmup = warmup
    }

    package var isValid: Bool {
        (weightKg.map { $0.isFinite && (0...10_000).contains($0) } ?? true)
            && (reps.map { (1...999).contains($0) } ?? true)
            && (rir.map { (0...3).contains($0) } ?? true)
    }

    func inheriting(_ scope: WorkoutSetDefaults?) -> Self {
        .init(weightKg: weightKg ?? scope?.weightKg, reps: reps ?? scope?.reps, rir: rir ?? scope?.rir,
              goodForm: goodForm ?? scope?.goodForm, warmup: warmup ?? scope?.warmup)
    }
}

package struct WorkoutRecoveryDefaults: Codable, Equatable, Sendable {
    package var energy: Int?
    package var soreness: Int?

    package init(energy: Int? = nil, soreness: Int? = nil) {
        self.energy = energy
        self.soreness = soreness
    }

    package var isValid: Bool {
        [energy, soreness].allSatisfy { $0.map { (1...5).contains($0) } ?? true }
    }
}

extension WorkoutEntry {
    package func nextSetInput(for exercise: Exercise) -> WorkoutSetDefaults {
        if let last = workingSets(for: exercise).last {
            return .init(weightKg: last.weight, reps: last.reps, rir: nil, goodForm: last.goodForm, warmup: false)
        }
        var values = (exercise.setDefaults ?? WorkoutSetDefaults()).inheriting(session.setDefaults)
        values.rir = nil
        if !visibleSets(for: exercise).isEmpty { values.warmup = false }
        return values
    }
}

extension TrainingLog {
    /// An edit made from the logger applies to this session and its matching plan step, if one exists.
    package mutating func setLoggerDefaults(workoutID: UUID, exerciseID: String?, values: WorkoutSetDefaults,
                                           recovery: WorkoutRecoveryDefaults?, now: Date = .now) throws {
        guard values.isValid, recovery?.isValid != false, var entry = active, entry.id == workoutID else {
            throw FileFormatError.message("The workout changed or the default values are invalid.")
        }
        try entry.session.setInputDefaults(exerciseID: exerciseID, values: values, recovery: recovery, now: now)
        entry.record.touch(now)
        if entry.programID == program.id, let index = program.steps.firstIndex(where: { $0.id == entry.session.id }),
           exerciseID == nil || program.steps[index].exercises.contains(where: { planned in
               planned.id == exerciseID && entry.session.exercises.contains { $0.id == exerciseID && $0.exerciseID == planned.exerciseID }
           }) {
            var template = program
            try template.steps[index].setInputDefaults(exerciseID: exerciseID, values: values, recovery: recovery, now: now)
            saveProgram(template, on: now)
        }
        active = entry
    }
}

extension TrainingSession {
    mutating func setInputDefaults(exerciseID: String?, values: WorkoutSetDefaults,
                                   recovery: WorkoutRecoveryDefaults?, now: Date) throws {
        if let exerciseID {
            guard let index = exercises.firstIndex(where: { $0.id == exerciseID }) else {
                throw FileFormatError.message("The exercise is no longer in this workout.")
            }
            exercises[index].setDefaults = values
            exercises[index].record.touch(now)
        } else {
            setDefaults = values
            if let recovery { recoveryDefaults = recovery }
        }
        record.touch(now)
        templateRecord.touch(now)
    }
}

package enum WorkoutDefaultField: String, Codable, CaseIterable, Sendable {
    case weightKg, reps, rir, goodForm, warmup, energy, soreness
}

package struct WorkoutDefaultsTarget: Sendable {
    enum Scope: Sendable { case active(UUID), program(UUID, UUID) }
    let scope: Scope
    let exerciseID: String?
    package let title: String
    package let includesRecovery: Bool
    package let values: WorkoutSetDefaults?
    package let recovery: WorkoutRecoveryDefaults?
}

extension CoachAction {
    package func workoutDefaultsTarget(in log: TrainingLog) throws -> WorkoutDefaultsTarget {
        let session: TrainingSession
        let scope: WorkoutDefaultsTarget.Scope
        if program == nil, step == nil, let active = log.active {
            session = active.session
            scope = .active(active.id)
        } else {
            let program = try selectedProgram(in: log)
            session = program.steps[try selectedStep(in: program)]
            scope = .program(program.id, session.id)
        }
        guard !session.isRest else { throw FileFormatError.message("Choose a workout step to edit its logging defaults.") }
        if exercise != nil {
            let lift = session.exercises[try selectedLift(in: session)]
            return .init(scope: scope, exerciseID: lift.id, title: lift.name, includesRecovery: false, values: lift.setDefaults, recovery: nil)
        }
        return .init(scope: scope, exerciseID: nil, title: session.name, includesRecovery: true,
                     values: session.setDefaults, recovery: session.recoveryDefaults)
    }

    package func defaultsDraft(for target: WorkoutDefaultsTarget) throws -> (WorkoutSetDefaults, WorkoutRecoveryDefaults?) {
        if !target.includesRecovery && (energy != nil || soreness != nil || clearDefaultFields?.contains(.energy) == true || clearDefaultFields?.contains(.soreness) == true) {
            throw FileFormatError.message("Recovery defaults apply to the whole workout.")
        }
        var values = target.values ?? WorkoutSetDefaults()
        var recovery = target.recovery ?? WorkoutRecoveryDefaults()
        let clear = Set(clearDefaultFields ?? [])
        if let weightKg { values.weightKg = weightKg } else if clear.contains(.weightKg) { values.weightKg = nil }
        if let reps { values.reps = reps } else if clear.contains(.reps) { values.reps = nil }
        values.rir = nil
        if let goodForm { values.goodForm = goodForm } else if clear.contains(.goodForm) { values.goodForm = nil }
        if let warmup { values.warmup = warmup } else if clear.contains(.warmup) { values.warmup = nil }
        if let energy { recovery.energy = energy } else if clear.contains(.energy) { recovery.energy = nil }
        if let soreness { recovery.soreness = soreness } else if clear.contains(.soreness) { recovery.soreness = nil }
        guard values.isValid, recovery.isValid else { throw FileFormatError.message("Check the weight, reps, or recovery rating.") }
        return (values, target.includesRecovery ? recovery : nil)
    }
}

extension TrainingLog {
    package mutating func saveInputDefaults(_ target: WorkoutDefaultsTarget, values: WorkoutSetDefaults,
                                            recovery: WorkoutRecoveryDefaults?, now: Date = .now) throws {
        guard values.isValid, recovery?.isValid != false else { throw FileFormatError.message("Check the default values.") }
        switch target.scope {
        case .active(let id):
            try setLoggerDefaults(workoutID: id, exerciseID: target.exerciseID, values: values, recovery: recovery, now: now)
        case .program(let programID, let stepID):
            var program = try program(matching: programID.uuidString)
            guard let index = program.steps.firstIndex(where: { $0.id == stepID }) else {
                throw FileFormatError.message("This workout step is no longer in the program.")
            }
            try program.steps[index].setInputDefaults(exerciseID: target.exerciseID, values: values, recovery: recovery, now: now)
            saveProgram(program, on: now)
        }
    }
}
