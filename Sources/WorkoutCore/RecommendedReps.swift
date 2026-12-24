import Foundation

extension Exercise {
    package var repRecommendation: Int { recommendedReps ?? high }

    package func estimatedRIR(completedReps: Int) -> Int {
        min(3, max(0, repRecommendation - completedReps))
    }
}

extension WorkingSet {
    package func estimatingRIR(for exercise: Exercise) -> WorkingSet {
        var result = WorkingSet(reps: reps, weight: weight,
                                rir: isWarmup ? nil : exercise.estimatedRIR(completedReps: reps),
                                isWarmup: isWarmup, goodForm: goodForm, id: id)
        result.record = record
        result.recommendedReps = isWarmup ? nil : exercise.repRecommendation
        return result
    }
}

extension CoachAction {
    package func changingRecommendedReps(in original: TrainingLog, now: Date = .now) throws -> (TrainingLog, String) {
        guard let exercise, let reps, (1...999).contains(reps) else {
            throw FileFormatError.message("Choose an exercise and recommended reps from 1 to 999.")
        }
        var log = original
        var plan = try selectedProgram(in: log)
        let steps = try step.map { _ in [try selectedStep(in: plan)] } ?? Array(plan.steps.indices)
        var changedIDs = Set<String>()
        for index in steps {
            for lift in plan.steps[index].exercises.indices {
                let value = plan.steps[index].exercises[lift]
                if value.matchesIdentity(exercise) {
                    plan.steps[index].exercises[lift].recommendedReps = reps
                    plan.steps[index].exercises[lift].record.touch(now)
                    changedIDs.insert(value.id)
                }
            }
        }
        // Extra exercises can be configured during their current session too.
        if var active = log.active, active.programID == plan.id {
            for index in active.session.exercises.indices {
                let value = active.session.exercises[index]
                let samePlacement = steps.contains { slot in
                    plan.steps[slot].id == active.session.id && plan.steps[slot].exercises.contains {
                        $0.id == value.id && $0.exerciseID == value.exerciseID && changedIDs.contains($0.id)
                    }
                }
                if samePlacement || (step == nil && changedIDs.isEmpty && value.matchesIdentity(exercise)) {
                    active.session.exercises[index].recommendedReps = reps
                    active.session.exercises[index].record.touch(now)
                    active.record.touch(now)
                    changedIDs.insert(value.id)
                }
            }
            log.active = active
        }
        guard !changedIDs.isEmpty else { throw FileFormatError.message("Choose an exercise in the selected program or active workout.") }
        log.saveProgram(plan, on: now)
        return (log, "Saved \(reps) recommended reps for \(exercise).")
    }
}

extension TrainingLog {
    package mutating func setRecommendedReps(_ reps: Int, exerciseID: String, programID: UUID, stepID: UUID) throws {
        let action = CoachAction(kind: .setRecommendedReps, exercise: exerciseID,
                                 program: programID.uuidString, step: stepID.uuidString, reps: reps)
        self = try action.changingRecommendedReps(in: self).0
    }
}
