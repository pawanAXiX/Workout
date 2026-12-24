import Foundation

package struct WorkoutSetInput {
    package var reps: String
    package var weight: String

    package init(reps: String, weight: String) {
        self.reps = reps
        self.weight = weight
    }

    package var parsedReps: Int? { Int(reps.trimmingCharacters(in: .whitespacesAndNewlines)) }
    package var parsedWeight: Double? {
        BodyMetricKind.weight.parse(weight, permitted: 0...10_000)
    }
    package var repsError: String? {
        guard let value = parsedReps, (1...999).contains(value) else { return "Enter whole reps from 1 to 999" }
        return nil
    }
    package var weightError: String? {
        guard !weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return parsedWeight == nil ? "Enter a weight from 0 to 10,000 kg, or leave it blank" : nil
    }
    package var isValid: Bool { repsError == nil && weightError == nil }
}

extension TrainingLog {
    package mutating func editActiveSet(workoutID: UUID, exerciseID: String, setID: UUID,
                                       expectedRevision: Date, reps: Int, weight: Double?,
                                       warmup: Bool, goodForm: Bool, now: Date = .now, reportedRIR: Int? = nil) throws {
        guard var entry = active, entry.id == workoutID,
              let exercise = entry.session.exercises.first(where: { $0.id == exerciseID }),
              let original = entry.visibleSets(for: exercise).first(where: { $0.id == setID }),
              original.record.updatedAt == expectedRevision else {
            throw FileFormatError.message("This set changed or is no longer available. Close the editor and open the set again.")
        }
        guard (1...999).contains(reps) else { throw FileFormatError.message("Enter whole reps from 1 to 999.") }
        var target = exercise
        target.recommendedReps = original.recommendedReps ?? exercise.repRecommendation
        let input = WorkingSet(reps: reps, weight: weight, rir: warmup ? nil : reportedRIR,
                               isWarmup: warmup, goodForm: goodForm, id: setID)
        let set = input.reportedRIR == nil ? input.estimatingRIR(for: target) : input
        try entry.replaceSet(set, exerciseID: exerciseID, replacing: setID, now: now)
        guard entry.workingSets(for: exercise).count <= exercise.sets else {
            throw FileFormatError.message("This exercise already has all its working sets. Keep this set as a warm-up or undo a working set first.")
        }
        entry.record.touch(now)
        active = entry
    }
}
