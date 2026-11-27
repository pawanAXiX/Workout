import Foundation

extension TrainingLog {
    package mutating func editNutrient(_ id: String, name: String, unit: String) throws {
        guard let index = nutrientDefinitions?.firstIndex(where: { $0.id == id }), var definitions = nutrientDefinitions else {
            throw FileFormatError.message("Choose a custom nutrient. Standard calorie and macro fields are part of the app format.")
        }
        let updated = NutrientDefinition(id: id, name: name, unit: unit)
        guard updated.isValid, !nutrients.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw FileFormatError.message("Use a unique nutrient name and a unit of g, mg or mcg.")
        }
        let grams: [String: Double] = ["g": 1, "mg": 0.001, "mcg": 0.000001]
        let multiplier = (grams[definitions[index].unit] ?? 1) / (grams[unit] ?? 1)
        var entries = nutritionEntries ?? []
        for index in entries.indices {
            if let value = entries[index].nutrientAmounts?[id] {
                let converted = value * multiplier
                guard converted.isFinite, (0...1000000).contains(converted) else {
                    throw FileFormatError.message("Some saved amounts are too large in that unit. Keep the current unit or edit those entries first.")
                }
                entries[index].nutrientAmounts?[id] = converted
            }
        }
        definitions[index] = updated
        nutrientDefinitions = definitions
        nutritionEntries = entries
    }

    package mutating func deleteNutrient(_ id: String) throws {
        guard nutrientDefinitions?.contains(where: { $0.id == id }) == true else {
            throw FileFormatError.message("Choose a custom nutrient. Standard calorie and macro fields are part of the app format.")
        }
        nutrientDefinitions?.removeAll { $0.id == id }
        for index in (nutritionEntries ?? []).indices { nutritionEntries?[index].nutrientAmounts?.removeValue(forKey: id) }
    }

    package mutating func editMeasurement(_ id: UUID, value: Double, kind: BodyMetricKind, date: Date, now: Date = .now) throws {
        guard let index = metrics.firstIndex(where: { $0.id == id && !$0.record.isDeleted }) else { throw FileFormatError.message("This measurement is no longer available.") }
        guard value.isFinite, kind.range.contains(value), date <= now else { throw FileFormatError.message("Enter a valid measurement and a date up to today.") }
        var updated = BodyMetric(date: date, kind: kind, value: value)
        updated.record = metrics[index].record; updated.record.touch(now)
        metrics[index] = updated
        metrics.sort { $0.date < $1.date }
    }

    package mutating func saveHistoricalWorkout(_ entry: WorkoutEntry, expectedRevision: Date, now: Date = .now) throws {
        guard let index = history.firstIndex(where: { $0.id == entry.id && !$0.record.isDeleted }), history[index].record.updatedAt == expectedRevision else {
            throw FileFormatError.message("This workout changed or was deleted. Reopen it before editing.")
        }
        let original = history[index]
        guard entry.programID == original.programID, entry.step == original.step, entry.cycle == original.cycle,
              !entry.record.isDeleted, entry.started <= now, let completed = entry.completed,
              completed >= entry.started, completed <= now, !entry.session.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              entry.session.name.count <= 120, (entry.note?.count ?? 0) <= 4000,
              entry.energy.map({ (1...5).contains($0) }) ?? true,
              entry.soreness.map({ (1...5).contains($0) }) ?? true,
              entry.session.exercises.count <= 40 else { throw FileFormatError.message("Check the workout name, dates, recovery values and exercise limits.") }
        var draft = self
        var updated = entry; updated.record = original.record; updated.record.touch(now)
        for key in updated.sets.keys {
            guard (updated.sets[key]?.count ?? 0) <= 500 else { throw FileFormatError.message("Keep fewer than 500 sets per exercise.") }
        }
        draft.history[index] = updated
        draft.history.sort { $0.started < $1.started }
        draft.recalculateHistoryDates(for: entry.programID, now: now)
        draft.record.touch(now)
        try draft.reconcileExerciseCatalog(previous: self)
        guard draft.isValid else { throw FileFormatError.message("Check the exercises, sets, reps, weights and target muscles.") }
        self = draft
    }

    package mutating func deleteHistoricalWorkout(_ id: UUID, now: Date = .now) throws {
        guard let index = history.firstIndex(where: { $0.id == id && !$0.record.isDeleted }) else { throw FileFormatError.message("Choose a saved workout log.") }
        let program = history[index].programID
        // Retain only the sync tombstone so an older cloud copy cannot restore deleted data.
        history[index].record.isDeleted = true; history[index].record.touch(now)
        history[index].sets = [:]; history[index].session.exercises = []
        history[index].session.name = "Deleted workout"
        history[index].session.note = nil; history[index].note = nil
        history[index].energy = nil; history[index].soreness = nil
        recalculateHistoryDates(for: program, now: now)
        record.touch(now)
    }

    private mutating func recalculateHistoryDates(for programID: UUID, now: Date) {
        let workouts = visibleHistory.filter { $0.programID == programID && !$0.session.isRest }
        guard var state = states[programID] else { return }
        state.lastCompletedDate = workouts.compactMap(\.completed).max()
        state.firstTrainingDate = workouts.compactMap(\.completed).min()
        state.record.touch(now)
        states[programID] = state
    }
}

extension WorkoutEntry {
    package mutating func replaceSet(_ set: WorkingSet, exerciseID: String, replacing id: UUID? = nil, now: Date = .now) throws {
        guard session.exercises.contains(where: { $0.id == exerciseID }), set.isValid else { throw FileFormatError.message("Choose a valid exercise and set.") }
        var values = sets[exerciseID, default: []]
        if let id {
            guard let index = values.firstIndex(where: { $0.id == id && !$0.record.isDeleted }), set.id == id else { throw FileFormatError.message("This set is no longer available.") }
            var updated = set; updated.record = values[index].record; updated.record.touch(now)
            values[index] = updated
        } else {
            guard !sets.values.joined().contains(where: { $0.id == set.id }), values.count < 500 else { throw FileFormatError.message("This set already exists or the set limit was reached.") }
            values.append(set)
        }
        sets[exerciseID] = values
    }
    package mutating func deleteSet(_ id: UUID, exerciseID: String) throws {
        guard let index = sets[exerciseID]?.firstIndex(where: { $0.id == id && !$0.record.isDeleted }) else { throw FileFormatError.message("This set is no longer available.") }
        sets[exerciseID]?.remove(at: index)
    }
    package mutating func deleteExercise(_ id: String) throws {
        guard let index = session.exercises.firstIndex(where: { $0.id == id }) else { throw FileFormatError.message("Choose an exercise in this log.") }
        let group = session.exercises[index].supersetID
        session.exercises.remove(at: index); sets.removeValue(forKey: id)
        if let group { for index in session.exercises.indices where session.exercises[index].supersetID == group { session.exercises[index].supersetID = nil } }
    }
}

extension TrainingLog {
    @discardableResult
    package mutating func createLibraryExercise(name: String, category: ExerciseCategory, muscles: [Muscle], now: Date = .now) throws -> UUID {
        if let existing = definition(matching: name) {
            guard existing.record.isDeleted else { throw FileFormatError.message("This exercise already exists in the library.") }
            try editLibraryExercise(existing.id, name: name, category: category, muscles: muscles, now: now)
            if let index = exerciseDefinitions?.firstIndex(where: { $0.id == existing.id }) { exerciseDefinitions?[index].record.isDeleted = false }
            return existing.id
        }
        var exercise = Exercise(name, 3, 8, 12, compound: category == .compound, muscles: muscles)
        exercise.definitionID = UUID()
        var value = ExerciseDefinition(exercise); value.record.touch(now)
        guard !Exercise.slug(name).isEmpty, name.count <= 120, !muscles.isEmpty, Set(muscles).count == muscles.count else { throw FileFormatError.message("Enter a name and at least one unique target muscle.") }
        exerciseDefinitions = (exerciseDefinitions ?? []) + [value]
        return value.id
    }
    package mutating func editLibraryExercise(_ id: UUID, name: String, category: ExerciseCategory, muscles: [Muscle], now: Date = .now) throws {
        guard let index = exerciseDefinitions?.firstIndex(where: { $0.id == id }), var catalog = exerciseDefinitions else { throw FileFormatError.message("Choose an existing library exercise.") }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = Exercise.slug(name)
        guard !slug.isEmpty, name.count <= 120, !muscles.isEmpty, Set(muscles).count == muscles.count,
              !catalog.contains(where: { $0.id != id && ($0.slug == slug || $0.previousSlugs.contains(slug)) }) else { throw FileFormatError.message("Use a unique name and at least one unique target muscle.") }
        if catalog[index].slug != slug {
            catalog[index].previousSlugs.insert(catalog[index].slug)
            catalog[index].previousSlugs.remove(slug)
        }
        catalog[index].name = name; catalog[index].slug = slug; catalog[index].category = category
        catalog[index].muscles = muscles; catalog[index].record.touch(now)
        exerciseDefinitions = catalog
    }
    package mutating func deleteLibraryExercise(_ id: UUID, now: Date = .now) throws {
        guard let index = exerciseDefinitions?.firstIndex(where: { $0.id == id && !$0.record.isDeleted }) else { throw FileFormatError.message("Choose an existing library exercise.") }
        exerciseDefinitions?[index].record.isDeleted = true
        exerciseDefinitions?[index].record.touch(now)
        // Keep the referenced identity for existing plans and historical logs.
    }
}

extension CoachWorkspace {
    package mutating func renameConversation(_ id: UUID, title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 120, let index = conversations.firstIndex(where: { $0.id == id }) else { throw FileFormatError.message("Choose an existing chat and a title of 1–120 characters.") }
        conversations[index].title = title; conversations[index].updatedAt = .now
    }
}
