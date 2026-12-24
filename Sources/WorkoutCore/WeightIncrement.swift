import Foundation

extension TrainingLog {
    /// Updates the running placement and, when requested, its exact planned counterpart.
    package mutating func setMachineWeightIncrement(_ enabled: Bool, workoutID: UUID,
                                                    placementID: String, exerciseID: UUID,
                                                    permanent: Bool, now: Date = .now) throws {
        guard var entry = active, entry.id == workoutID,
              let index = entry.session.exercises.firstIndex(where: { $0.id == placementID && $0.exerciseID == exerciseID && !$0.record.isDeleted }) else {
            throw FileFormatError.message("This exercise changed. Reopen its settings and try again.")
        }
        var editedPlan: Program?
        if permanent {
            guard var plan = programs.first(where: { $0.id == entry.programID && !$0.record.isDeleted }),
                  let step = plan.steps.firstIndex(where: { $0.id == entry.session.id }),
                  let lift = plan.steps[step].exercises.firstIndex(where: { $0.id == placementID && $0.exerciseID == exerciseID && !$0.record.isDeleted }) else {
                throw FileFormatError.message("This exercise no longer matches the saved workout.")
            }
            plan.steps[step].exercises[lift].machineWeightIncrement = enabled ? true : nil
            plan.steps[step].exercises[lift].aiSuggestion = nil
            plan.steps[step].exercises[lift].record.touch(now)
            editedPlan = plan
        }
        entry.session.exercises[index].machineWeightIncrement = enabled ? true : nil
        entry.session.exercises[index].aiSuggestion = nil
        entry.session.exercises[index].record.touch(now)
        entry.record.touch(now)
        active = entry
        if let editedPlan { saveProgram(editedPlan, on: now) }
    }
}
