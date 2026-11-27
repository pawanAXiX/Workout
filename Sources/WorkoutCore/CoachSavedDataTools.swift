import Foundation

extension CoachAction {
    func applyingSavedData(to log: inout TrainingLog, now: Date, calendar: Calendar) throws -> String {
        func fail(_ text: String) -> FileFormatError { .message(text) }
        if [.createLibraryExercise, .editLibraryExercise, .deleteLibraryExercise].contains(kind) {
            if kind == .createLibraryExercise {
                guard let name, let muscles else { throw fail("Choose an exercise name and target muscles.") }
                try log.createLibraryExercise(name: name, category: category ?? .compound, muscles: muscles, now: now)
                return "Added \(name) to the exercise library."
            }
            guard let entryID, let existing = log.definition(matching: entryID.uuidString) else { throw fail("Choose a canonical exercise UUID from getAppState.") }
            if kind == .deleteLibraryExercise {
                try log.deleteLibraryExercise(entryID, now: now)
                return "Removed \(existing.name) from library suggestions; existing workout occurrences retain their identity."
            }
            guard name != nil || category != nil || muscles != nil else { throw fail("Supply library fields to change.") }
            try log.editLibraryExercise(entryID, name: name ?? existing.name, category: category ?? existing.category, muscles: muscles ?? existing.muscles, now: now)
            return "Updated the shared exercise library. Completed workout snapshots were retained."
        }
        if kind == .editNutrient || kind == .deleteNutrient {
            guard let nutrientID, let existing = log.nutrientDefinitions?.first(where: { $0.id == nutrientID }) else { throw fail("Choose a custom nutrient ID from getNutritionData.") }
            if kind == .deleteNutrient { try log.deleteNutrient(nutrientID); return "Deleted \(existing.name) and its saved amounts." }
            guard name != nil || nutrientUnit != nil else { throw fail("Supply a name or unit to change.") }
            try log.editNutrient(nutrientID, name: name ?? existing.name, unit: nutrientUnit ?? existing.unit)
            return "Updated \(name ?? existing.name); saved amounts were converted if the unit changed."
        }
        if kind == .editMeasurement {
            guard let entryID, let existing = log.metrics.first(where: { $0.id == entryID && !$0.record.isDeleted }) else { throw fail("Choose an exact measurement ID from getMeasurementData.") }
            let selectedKind = try metric.map { text in
                guard let kind = BodyMetricKind.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(text) == .orderedSame }) else { throw fail("Choose Weight, Height, Waist or Body fat.") }
                return kind
            } ?? existing.kind
            let date = try day.map { key in
                guard let date = DayKey.date(from: key, calendar: calendar) else { throw fail("Use a valid YYYY-MM-DD date.") }; return date
            } ?? existing.date
            guard day != nil || measurementValue != nil || metric != nil else { throw fail("Supply a measurement value, type or date to change.") }
            try log.editMeasurement(entryID, value: measurementValue ?? existing.value, kind: selectedKind, date: date, now: now)
            return "Updated the saved measurement."
        }
        guard let entryID, var workout = log.visibleHistory.first(where: { $0.id == entryID }) else { throw fail("Choose an exact saved workout ID from getWorkoutData.") }
        if kind == .deleteWorkoutLog {
            try log.deleteHistoricalWorkout(entryID, now: now)
            return "Deleted the workout log and its recorded sets. App calculations now exclude it."
        }
        let revision = workout.record.updatedAt
        if kind == .editWorkoutLog {
            guard day != nil || name != nil || note != nil || energy != nil || soreness != nil || deload != nil else { throw fail("Supply workout fields to change.") }
            if let day {
                guard let date = DayKey.date(from: day, calendar: calendar), date <= now else { throw fail("Choose a valid saved-workout date up to today.") }
                let duration = max(0, (workout.completed ?? workout.started).timeIntervalSince(workout.started))
                let time = workout.started.timeIntervalSince(calendar.startOfDay(for: workout.started))
                workout.started = min(date.addingTimeInterval(time), now)
                workout.completed = min(workout.started.addingTimeInterval(duration), now)
            }
            if let name { workout.session.name = name }
            if let note { workout.note = note.isEmpty ? nil : note }
            if let energy { guard (0...5).contains(energy) else { throw fail("Use energy 1–5, or 0 to clear.") }; workout.energy = energy == 0 ? nil : energy }
            if let soreness { guard (0...5).contains(soreness) else { throw fail("Use soreness 1–5, or 0 to clear.") }; workout.soreness = soreness == 0 ? nil : soreness }
            if let deload { workout.isDeload = deload }
        } else if kind == .addWorkoutLogExercise {
            guard !workout.session.isRest, workout.session.exercises.count < 40 else { throw fail("Choose a workout log with fewer than 40 exercises.") }
            var lift = try exerciseDraft(in: log, now: now)
            guard !lift.muscles.isEmpty, !workout.session.exercises.contains(where: { $0.exerciseID == lift.exerciseID }) else { throw fail("Choose a different exercise with target muscles.") }
            lift.record = Record(); lift.supersetID = nil
            workout.session.exercises.append(lift)
        } else {
            guard let exercise else { throw fail("Choose an exercise placement ID in this workout log.") }
            let lift = try matchingLift(exercise, in: workout.session.exercises)
            switch kind {
            case .deleteWorkoutLogExercise: try workout.deleteExercise(lift.id)
            case .editWorkoutLogExercise:
                let index = workout.session.exercises.firstIndex(where: { $0.id == lift.id })!
                var updated = prescribed(lift, on: now)
                if let replacement {
                    let source = try matchingLift(replacement, in: log.availableExercises)
                    updated.definitionID = source.exerciseID; updated.name = source.name
                    updated.category = source.category; updated.muscles = source.muscles; updated.aliases = []
                }
                if let name { updated.name = name }
                if let note { updated.note = note.isEmpty ? nil : note }
                guard !updated.name.isEmpty, updated.hasValidPrescription, !updated.muscles.isEmpty else { throw fail("Check the exercise name, targets and muscles.") }
                workout.session.exercises[index] = updated
            case .saveWorkoutLogSet, .deleteWorkoutLogSet:
                let existing: WorkingSet?
                if let setID {
                    guard let set = workout.visibleSets(for: lift).first(where: { $0.id == setID }) else { throw fail("This set is no longer available. Read the workout again.") }
                    existing = set
                } else { existing = nil }
                if kind == .deleteWorkoutLogSet {
                    guard let setID else { throw fail("Supply an exact setID to delete.") }
                    try workout.deleteSet(setID, exerciseID: lift.id)
                } else {
                    guard let count = reps ?? existing?.reps else { throw fail("Supply reps for a new set.") }
                    guard !(bodyweight == true && weightKg != nil) else { throw fail("Choose bodyweight or a numeric weight.") }
                    let recommendation = recommendedReps ?? existing?.recommendedReps
                    let rir = recommendation.map { min(3, max(0, $0 - count)) } ?? existing?.rir
                    var set = WorkingSet(reps: count, weight: bodyweight == true ? nil : (weightKg ?? existing?.weight), rir: rir,
                        isWarmup: warmup ?? existing?.isWarmup ?? false, goodForm: goodForm ?? existing?.goodForm ?? true, id: existing?.id ?? UUID())
                    set.recommendedReps = recommendation
                    try workout.replaceSet(set, exerciseID: lift.id, replacing: existing?.id, now: now)
                }
            default: throw fail("Choose a saved-data edit action.")
            }
        }
        try log.saveHistoricalWorkout(workout, expectedRevision: revision, now: now)
        return "Updated the workout log. App calculations now use the saved values."
    }
}
