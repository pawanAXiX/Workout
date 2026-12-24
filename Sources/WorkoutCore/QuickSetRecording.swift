import Foundation

extension WorkoutEntry {
    package func quickSetTargetRevision(for exercise: Exercise) -> Date {
        let lastSetChange = sets[exercise.id, default: []].lazy
            .map(\.record.updatedAt)
            .max() ?? .distantPast
        return max(exercise.record.updatedAt, lastSetChange)
    }
}

extension TrainingLog {
    package enum QuickSetRecording {
        case recorded, alreadyLogged, refreshNeeded
    }

    package mutating func recordQuickSet(_ set: WorkingSet, sessionID: UUID?, exerciseID: String?,
                                       expectedSet: Int?, issuedAt: Date, targetRevision: Date? = nil,
                                       at date: Date) -> QuickSetRecording {
        guard let sessionID, let exerciseID, let expectedSet, expectedSet > 0 else { return .refreshNeeded }
        let workout = unfinishedWorkouts.first { $0.id == sessionID }
            ?? visibleHistory.last { $0.id == sessionID }
        guard let workout, let exercise = workout.session.exercises.first(where: { $0.id == exerciseID })
        else { return .refreshNeeded }

        if let previous = workout.sets[exerciseID]?.first(where: { $0.id == set.id }) {
            return previous.record.isDeleted || previous.isWarmup ? .refreshNeeded : .alreadyLogged
        }

        let count = workout.workingSets(for: exercise).count
        if count >= expectedSet { return .alreadyLogged }
        let currentRevision = workout.quickSetTargetRevision(for: exercise)
        // The revision comes from the phone’s snapshot. Older clients only send their issue date.
        let matchesRevision = targetRevision.map { $0 == currentRevision } ?? (issuedAt >= currentRevision)
        guard active?.id == sessionID, workout.recommendedNextExercise?.id == exerciseID,
              count + 1 == expectedSet, matchesRevision, set.reps > 0, set.isValid, !set.isWarmup,
              !workout.sets.values.joined().contains(where: { $0.id == set.id })
        else { return .refreshNeeded }

        record(set, for: exerciseID, at: date)
        return .recorded
    }
}
