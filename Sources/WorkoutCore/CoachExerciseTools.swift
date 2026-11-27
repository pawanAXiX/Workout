import Foundation

extension CoachAction {
    package func exerciseDraft(in log: TrainingLog, now: Date = .now) throws -> Exercise {
        var draft: Exercise
        if let exercise {
            draft = try matchingLift(exercise, in: log.availableExercises)
            draft.muscles = ExerciseCatalog.muscles(for: draft)
        } else {
            if kind == .addCustomExercise, let name,
               log.definition(matching: name) != nil || log.availableExercises.contains(where: { $0.slug == Exercise.slug(name) }) {
                throw FileFormatError.message("This exercise already exists. Use the existing exercise instead of creating another.")
            }
            draft = Exercise(name ?? "", 3, 8, 12)
        }
        let result = prescribed(draft, on: now)
        guard result.hasValidPrescription else {
            throw FileFormatError.message("Use 1–30 sets, a rep range within 1–999 and 15–900 seconds of rest.")
        }
        return result
    }

    package func muscleEditorTarget(in log: TrainingLog) throws -> (exercise: Exercise, historyID: UUID?) {
        guard let exercise else { throw FileFormatError.message("Choose an exercise to set its muscles.") }
        if let entryID {
            guard let workout = log.visibleHistory.first(where: { $0.id == entryID }) else {
                throw FileFormatError.message("Choose an existing logged workout.")
            }
            return (try matchingLift(exercise, in: workout.session.exercises), entryID)
        }
        if step != nil {
            let program = log.program
            return (try matchingLift(exercise, in: program.steps[try selectedStep(in: program)].exercises), nil)
        }
        if let active = log.active, let match = try? matchingLift(exercise, in: active.session.exercises) {
            return (match, nil)
        }
        return (try matchingLift(exercise, in: log.program.steps.flatMap(\.exercises)), nil)
    }

    package func swapReplacement(for current: Exercise, in log: TrainingLog) throws -> Exercise {
        guard let name = replacement?.trimmingCharacters(in: .whitespacesAndNewlines),
              !Exercise.key(name).isEmpty else { throw FileFormatError.message("Choose a replacement exercise.") }
        if customReplacement == true {
            var draft = current
            draft.name = name
            draft.definitionID = nil
            return draft
        }
        return try matchingLift(name, in: log.availableExercises)
    }

    func matchingLift(_ selector: String, in lifts: [Exercise]) throws -> Exercise {
        let matches = lifts.filter {
            $0.id.caseInsensitiveCompare(selector) == .orderedSame || $0.exerciseID.uuidString.caseInsensitiveCompare(selector) == .orderedSame || $0.slug == Exercise.slug(selector)
        }
        guard matches.count == 1, let item = matches.first else {
            throw FileFormatError.message("Choose one exercise by exact name or ID. Include the workout step if the name appears more than once.")
        }
        return item
    }
}
