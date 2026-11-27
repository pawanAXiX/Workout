import Foundation

extension TrainingSession {
    package mutating func addPlannedExercise(_ source: Exercise) throws {
        guard !isRest, exercises.count < 40 else {
            throw FileFormatError.message("Choose a workout with fewer than 40 exercises.")
        }
        var exercise = source
        exercise.name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Exercise.key(exercise.name).isEmpty, exercise.hasValidPrescription, !exercise.muscles.isEmpty else {
            throw FileFormatError.message("Enter an exercise name, valid prescription, and at least one muscle group.")
        }
        guard !exercises.contains(where: { $0.exerciseID == exercise.exerciseID }) else {
            throw FileFormatError.message("This exercise is already in the workout.")
        }
        exercise.record = Record()
        exercise.isExtra = nil
        exercise.isOptional = nil
        exercises.append(exercise)
    }
}
