import Foundation

package struct SetTargets: Sendable {
    package var reps: Int
    package var weight: Double?
    package var loadUnavailable = false
    package var adjustedForEquipment = false
}

package struct Progression: Sendable {
    package let previous: [WorkingSet]
    package let previousExercise: String?
    package let previousHit: [WorkingSet]
    package let previousHitExercise: String?
    package let targets: [SetTargets]
    package let message: String?
}

package struct MuscleTraining: Identifiable, Sendable {
    package let muscle: Muscle
    package let sessions: Int
    package let sets: Int
    package var id: Muscle { self.muscle }
}

package struct PersonalRecord: Identifiable, Sendable {
    package let exerciseID: UUID
    package let exercise: String
    package let set: WorkingSet
    package let date: Date
    package let estimatedMax: Double
    package let isLatestBest: Bool
    package var id: UUID { self.set.id }
}

extension TrainingLog {
    package func progression(for exercise: Exercise, deload: Bool, now: Date = .now) -> Progression {
        if let placement = currentPlacement(matching: exercise) {
            if progressionMethod == .adaptive {
                return adaptiveTargets(placement.exercise, programID: placement.programID, stepID: placement.stepID, entry: nil, deload: deload)
            }
            return progression(for: placement.exercise, programID: placement.programID, stepID: placement.stepID, deload: deload, excluding: nil, now: now)
        }
        return noHistoryProgression(for: exercise, deload: deload)
    }

    package func progression(for exercise: Exercise, in entry: WorkoutEntry, deload: Bool, now: Date = .now, calendar: Calendar = .current) -> Progression {
        if progressionMethod == .adaptive {
            return adaptiveTargets(exercise, programID: entry.programID, stepID: entry.session.id, entry: entry, deload: deload)
        }
        let result = progression(for: exercise, programID: entry.programID, stepID: entry.session.id, deload: deload, excluding: entry.id, now: now)
        let liveSets = entry.workingSets(for: exercise)
        let liveWeight = uniformWorkingWeight(liveSets)
        let liveTargets: (targets: [SetTargets], message: String)?
        if liveSets.isEmpty || exercise.suggestionReps != nil || exercise.suggestionWeightKg != nil || deload {
            liveTargets = nil
        } else {
            var adaptive = deterministicTargets(for: exercise, previous: liveSets, lift: exercise, deload: deload, latestWeight: liveWeight)
            if !deload, liveSets.count < exercise.sets, let last = liveSets.last {
                let nextReps = last.goodForm
                    ? min(exercise.high, max(exercise.low, last.reps + 1))
                    : min(exercise.high, max(exercise.low, last.reps))
                if adaptive.targets.indices.contains(liveSets.count) {
                    adaptive.targets[liveSets.count] = SetTargets(reps: nextReps, weight: last.weight)
                }
            }
            liveTargets = adaptive
        }
        let hit = visibleHistory.filter { $0.completed != nil && $0.started <= entry.started }.sorted { $0.started > $1.started }.compactMap { candidate -> (WorkoutEntry, Exercise, [WorkingSet])? in
            guard candidate.id != entry.id, candidate.programID == entry.programID,
                  candidate.session.id == entry.session.id, !candidate.isDeload, !candidate.session.isRest,
                  let lift = candidate.session.exercises.first(where: {
                      $0.id == exercise.id && $0.exerciseID == exercise.exerciseID && !$0.record.isDeleted
                  }) else { return nil }
            let sets = candidate.workingSets(for: lift)
            guard !sets.isEmpty else { return nil }
            return (candidate, lift, sets)
        }.first
        return Progression(previous: result.previous, previousExercise: result.previousExercise,
                           previousHit: hit?.2 ?? [],
                           previousHitExercise: hit?.1.name,
                           targets: liveTargets?.targets ?? result.targets,
                           message: liveTargets?.message ?? result.message)
    }

    private struct PlacementScope {
        var programID: UUID
        var stepID: UUID
        var exercise: Exercise
    }

    private func currentPlacement(matching exercise: Exercise) -> PlacementScope? {
        for program in programs where !program.record.isDeleted {
            for step in program.steps where !step.record.isDeleted {
                if let lift = step.exercises.first(where: { $0.id == exercise.id && $0.exerciseID == exercise.exerciseID && !$0.record.isDeleted }) {
                    if program.id == selectedProgramID {
                        return PlacementScope(programID: program.id, stepID: step.id, exercise: lift)
                    }
                }
            }
        }
        for program in programs where !program.record.isDeleted {
            for step in program.steps where !step.record.isDeleted {
                if let lift = step.exercises.first(where: { $0.id == exercise.id && $0.exerciseID == exercise.exerciseID && !$0.record.isDeleted }) {
                    return PlacementScope(programID: program.id, stepID: step.id, exercise: lift)
                }
            }
        }
        return nil
    }

    private func progression(for exercise: Exercise, programID: UUID, stepID: UUID, deload: Bool, excluding entryID: UUID?, now: Date) -> Progression {
        let matches = scopedProgressionMatches(for: exercise, programID: programID, stepID: stepID, placementID: exercise.id, exerciseID: exercise.exerciseID, excluding: entryID)
        guard let match = matches.first else {
            return noHistoryProgression(for: exercise, deload: deload)
        }
        let previous = match.workingSets
        let lift = match.lift
        let latestWeight = uniformWorkingWeight(previous)

        if let manual = manualTargets(for: exercise, previous: previous, deload: deload, latestWeight: latestWeight) {
            return Progression(previous: previous, previousExercise: lift.name, previousHit: previous, previousHitExercise: lift.name, targets: manual.targets, message: manual.message)
        }

        if let ai = freshAISuggestion(for: exercise, programID: programID, stepID: stepID, basisWorkoutID: match.entry.id, basisRevision: match.entry.record.updatedAt, previous: previous, latestWeight: latestWeight, deload: deload, now: now) {
            return Progression(previous: previous, previousExercise: lift.name, previousHit: previous, previousHitExercise: lift.name, targets: ai.targets, message: ai.message)
        }

        let deterministic = deterministicTargets(for: exercise, previous: previous, lift: lift, deload: deload, latestWeight: latestWeight)
        return Progression(previous: previous, previousExercise: lift.name, previousHit: previous, previousHitExercise: lift.name, targets: deterministic.targets, message: deterministic.message)
    }

    private func noHistoryProgression(for exercise: Exercise, deload: Bool) -> Progression {
        let targets = (0..<max(0, exercise.sets)).map { _ in
            SetTargets(reps: exercise.suggestionReps ?? exercise.low, weight: exercise.suggestionWeightKg)
        }
        let message: String?
        if exercise.suggestionReps != nil || exercise.suggestionWeightKg != nil {
            message = "Using your saved suggestion where set; other values follow your progression."
        } else if deload {
            message = "Deload week. Choose a lighter working weight."
        } else {
            message = "No previous logged sets for this exercise placement yet. Start with a comfortable weight and good form."
        }
        return Progression(previous: [], previousExercise: nil, previousHit: [], previousHitExercise: nil, targets: targets, message: message)
    }

    private func manualTargets(for exercise: Exercise, previous: [WorkingSet], deload: Bool, latestWeight: Double?) -> (targets: [SetTargets], message: String)? {
        guard exercise.suggestionReps != nil || exercise.suggestionWeightKg != nil else { return nil }
        let targets = (0..<max(0, exercise.sets)).map { index -> SetTargets in
            let prior = previous.indices.contains(index) ? previous[index] : previous.last
            let fallback = deterministicTarget(for: exercise, index: index, previous: previous, latestWeight: latestWeight, deload: deload)
            let reps = exercise.suggestionReps ?? fallback.reps
            let weight = exercise.suggestionWeightKg ?? (deload ? deloadWeight(from: prior?.weight ?? latestWeight, exercise: exercise) : fallback.weight)
            return SetTargets(reps: reps, weight: weight)
        }
        return (targets, "Using your saved suggestion where set; other values follow your progression.")
    }

    private func freshAISuggestion(for exercise: Exercise, programID: UUID, stepID: UUID, basisWorkoutID: UUID, basisRevision: Date, previous: [WorkingSet], latestWeight: Double?, deload: Bool, now: Date) -> (targets: [SetTargets], message: String)? {
        guard let suggestion = exercise.aiSuggestion,
              suggestion.isValid,
              suggestion.programID == programID,
              suggestion.stepID == stepID,
              suggestion.placementID == exercise.id,
              suggestion.exerciseID == exercise.exerciseID,
              suggestion.basisWorkoutID == basisWorkoutID,
              suggestion.basisRevision == basisRevision,
              suggestion.targetSets == exercise.sets, suggestion.targetLow == exercise.low, suggestion.targetHigh == exercise.high,
              (suggestion.weightIncrementKg ?? 2.5) == exercise.weightIncrementKg,
              (exercise.low...exercise.high).contains(suggestion.reps), !deload else { return nil }
        let age = now.timeIntervalSince(suggestion.generatedAt)
        guard age >= -300 && age < AIProgressionSuggestions.refreshInterval else { return nil }
        let targets = (0..<max(0, exercise.sets)).map { index -> SetTargets in
            let prior = previous.indices.contains(index) ? previous[index] : previous.last
            let deterministic = deterministicTarget(for: exercise, index: index, previous: previous, latestWeight: latestWeight, deload: deload)
            let weight = suggestion.weightKg ?? (deload ? deloadWeight(from: prior?.weight ?? latestWeight, exercise: exercise) : deterministic.weight)
            return SetTargets(reps: suggestion.reps, weight: weight)
        }
        let reason = suggestion.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return (targets, "AI suggestion: \(reason)")
    }

    private func deterministicTargets(for exercise: Exercise, previous: [WorkingSet], lift: Exercise, deload: Bool, latestWeight: Double?) -> (targets: [SetTargets], message: String) {
        let passed = previous.count >= max(exercise.sets, lift.sets)
            && previous.allSatisfy { $0.goodForm && $0.reps >= max(lift.high, exercise.high) }
        let allGoodForm = previous.allSatisfy(\.goodForm)
        let uniform = latestWeight != nil
        let raise = passed && uniform && (latestWeight ?? 0) > 0
        let targets = (0..<max(0, exercise.sets)).map { index in
            deterministicTarget(for: exercise, index: index, previous: previous, latestWeight: latestWeight, deload: deload, eligibleToRaise: passed)
        }
        let reps = targets.map { String($0.reps) }.joined(separator: ", ")
        let message: String
        if deload {
            message = "Deload week. Aim for about 80% of your last working weight."
        } else if raise {
            message = "All sets reached the top with good form. Try a small increase and build reps back from \(exercise.low)."
        } else if !allGoodForm {
            message = "Keep the same weight and repeat \(reps) reps with good form before adding load."
        } else if passed && !uniform {
            message = "You reached the rep target, but load was not uniform. Keep the same weight and aim for \(reps) reps with good form."
        } else if passed {
            message = "You reached the rep target. Keep the same weight and aim for \(reps) reps with good form."
        } else if previous.count < max(exercise.sets, lift.sets) {
            message = "Keep the same weight and aim for \(reps) reps with good form. Log all planned sets before increasing load."
        } else {
            message = "Keep the same weight and aim for \(reps) reps with good form."
        }
        return (targets, message)
    }

    private func deterministicTarget(for exercise: Exercise, index: Int, previous: [WorkingSet], latestWeight: Double?, deload: Bool, eligibleToRaise: Bool? = nil) -> SetTargets {
        let prior = previous.last
        let passed = previous.count >= exercise.sets && previous.allSatisfy { $0.goodForm && $0.reps >= exercise.high }
        let uniform = latestWeight != nil
        let raise = (eligibleToRaise ?? passed) && uniform && (latestWeight ?? 0) > 0
        let weight: Double?
        if deload {
            weight = deloadWeight(from: prior?.weight ?? latestWeight, exercise: exercise)
        } else if raise {
            weight = latestWeight.map { $0 + exercise.weightIncrementKg <= 10_000 ? $0 + exercise.weightIncrementKg : $0 }
        } else {
            weight = prior?.weight ?? latestWeight
        }
        let reps: Int
        if raise || deload {
            reps = exercise.low
        } else if previous.allSatisfy(\.goodForm), let prior {
            reps = min(exercise.high, max(exercise.low, prior.reps + 1))
        } else if let prior {
            reps = min(exercise.high, max(exercise.low, prior.reps))
        } else {
            reps = exercise.low
        }
        return SetTargets(reps: reps, weight: weight)
    }

    private func uniformWorkingWeight(_ sets: [WorkingSet]) -> Double? {
        guard let first = sets.first?.weight else { return nil }
        guard sets.allSatisfy({ $0.weight == first }) else { return nil }
        return first
    }

    func deloadWeight(from weight: Double?, exercise: Exercise) -> Double? {
        weight.map {
            if exercise.machineWeightIncrement == true {
                let reduction = ($0 * 0.2 / exercise.weightIncrementKg).rounded(.up) * exercise.weightIncrementKg
                return $0 > reduction ? $0 - reduction : $0
            }
            return max(0, ($0 * 0.8 * 2).rounded(.down) / 2)
        }
    }

    package func warmupTargets(for exercise: Exercise, load: Double?) -> [SetTargets] {
        guard exercise.category == .compound, let load, load > 0 else { return [] }
        return [(0.4, 8), (0.6, 5), (0.75, 3)].map { fraction, reps in
            let reduction = ((load * (1 - fraction)) / exercise.weightIncrementKg).rounded(.up) * exercise.weightIncrementKg
            let weight = exercise.machineWeightIncrement == true
                ? (load > reduction ? load - reduction : load)
                : (load * fraction * 2).rounded(.down) / 2
            return SetTargets(reps: reps, weight: weight)
        }
    }

    package func muscleTraining(actual: Bool) -> [MuscleTraining] {
        let recent = visibleHistory.filter {
            $0.programID == program.id && !$0.session.isRest && $0.cycle == state.cycleIndex
        }
        let lifts: [[(Exercise, Int)]] = actual
            ? recent.map { entry in entry.session.exercises.map { ($0, entry.workingSets(for: $0).count) } }
            : program.steps.map { $0.exercises.map { ($0, $0.sets) } }
        return Muscle.allCases.map { muscle in
            let counts = lifts.map { group in
                group.filter { ExerciseCatalog.muscles(for: $0.0).contains(muscle) }.reduce(0) { $0 + $1.1 }
            }
            return MuscleTraining(muscle: muscle, sessions: counts.filter { $0 > 0 }.count, sets: counts.reduce(0, +))
        }
    }

    package func records() -> [PersonalRecord] {
        var best: [UUID: PersonalRecord] = [:]
        let workouts = visibleHistory.filter { $0.completed != nil && !$0.session.record.isDeleted && !$0.session.isRest && !$0.isDeload }.sorted { $0.started < $1.started }
        for entry in workouts {
            for lift in entry.session.exercises where !lift.record.isDeleted {
                let key = lift.exerciseID
                for set in entry.workingSets(for: lift) {
                    guard let max = set.estimatedMax, max > (best[key]?.estimatedMax ?? 0) else { continue }
                    best[key] = PersonalRecord(exerciseID: key, exercise: definition(id: key)?.name ?? lift.name, set: set, date: entry.started,
                                               estimatedMax: max, isLatestBest: entry.id == workouts.last?.id)
                }
            }
        }
        return best.values.sorted { $0.date > $1.date }
    }

    package func latestMeasurement(_ kind:BodyMetricKind) -> BodyMetric? {
        metrics.filter { !$0.record.isDeleted && $0.kind == kind }.max {
            if $0.date == $1.date { return $0.record.updatedAt < $1.record.updatedAt }
            return $0.date < $1.date
        }
    }

    package mutating func logMetric(_ value: Double, kind: BodyMetricKind, on date: Date = .now) {
        guard value.isFinite, kind.range.contains(value) else { return }
        metrics.append(.init(date: date, kind: kind, value: value))
    }

    @discardableResult
    package mutating func saveMeasurements(_ readings: [BodyMetricKind: Double],
                                          on date: Date, calendar: Calendar = .current) -> Bool {
        guard !readings.isEmpty,
              readings.allSatisfy({ $0.value.isFinite && $0.key.range.contains($0.value) }) else { return false }
        for kind in BodyMetricKind.allCases {
            guard let value = readings[kind] else { continue }
            var measurement = BodyMetric(date: date, kind: kind, value: value)
            if let index = metrics.lastIndex(where: {
                !$0.record.isDeleted && $0.kind == kind && calendar.isDate($0.date, inSameDayAs: date)
            }) {
                measurement.record = metrics[index].record
                measurement.record.touch()
                metrics[index] = measurement
            } else {
                metrics.append(measurement)
            }
        }
        return true
    }

    package mutating func removeMetric(_ id: UUID) {
        guard let index = metrics.firstIndex(where: { $0.id == id }) else { return }
        metrics[index].record.isDeleted = true
        metrics[index].record.touch()
    }

    package func streak(calendar: Calendar = .current, on date: Date) -> Int {
        let entries = visibleHistory.filter { !$0.session.isRest && $0.programID == program.id }
        let logged = Set(entries.map { calendar.startOfDay(for: $0.started) })
        let recovery = Set(visibleHistory.filter { $0.session.isRest && $0.programID == program.id }
            .map { calendar.startOfDay(for: $0.started) })
        var day = calendar.startOfDay(for: date)
        if !logged.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var streak = 0
        while true {
            if logged.contains(day) { streak += 1 }
            else if !isClosed(on: day, calendar: calendar), !recovery.contains(day), !isPaused(on: day, calendar: calendar) { break }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return streak
    }
}
