import Foundation

extension TrainingLog {
    package func nextWorkingTarget(for exercise: Exercise, in workout: WorkoutEntry) -> SetTargets? {
        let targets = progression(for: exercise, in: workout, deload: workout.isDeload).targets
        let count = workout.workingSets(for: exercise).count
        return targets.indices.contains(count) ? targets[count] : nil
    }

    package func warmupWorkingLoad(for exercise: Exercise, in workout: WorkoutEntry, entered: Double? = nil) -> Double? {
        entered ?? workout.nextSetInput(for: exercise).weightKg ?? nextWorkingTarget(for: exercise, in: workout)?.weight
    }
}

extension CoachAction {
    package func activeSetExercise(in log: TrainingLog) throws -> Exercise {
        guard let workout = log.active else { throw FileFormatError.message("Start a workout first.") }
        if let exercise {
            if let index = try? selectedLift(in: workout.session) { return workout.session.exercises[index] }
            let matches = workout.session.exercises.filter { Exercise.key($0.name) == Exercise.key(exercise) }
            if matches.count == 1, let match = matches.first { return match }
            throw FileFormatError.message("Choose an exact exercise in the active workout.")
        }
        guard let next = workout.recommendedNextExercise else {
            throw FileFormatError.message("Choose an exercise in the active workout.")
        }
        return next
    }

    package func logSetInput(in log: TrainingLog) throws -> WorkingSet {
        guard let workout = log.active else { throw FileFormatError.message("Start a workout first.") }
        let exercise = try activeSetExercise(in: log)
        if bodyweight == true && weightKg != nil { throw FileFormatError.message("Choose bodyweight or a weight in kilograms.") }
        let defaults = useSetDefaults == true ? workout.nextSetInput(for: exercise) : WorkoutSetDefaults()
        guard let count = reps ?? defaults.reps else {
            throw FileFormatError.message("Enter reps or save a first-set rep default for this exercise.")
        }
        let warm = warmup ?? defaults.warmup ?? false
        let set = WorkingSet(reps: count, weight: bodyweight == true ? nil : weightKg ?? defaults.weightKg,
                             rir: warm ? nil : exercise.estimatedRIR(completedReps: count), isWarmup: warm, goodForm: goodForm ?? defaults.goodForm ?? true)
        guard set.isValid, set.reps > 0 else { throw FileFormatError.message("Check the reps and weight.") }
        return set.estimatingRIR(for: exercise)
    }

    package func suggestedSetInput(for exercise: Exercise, in log: TrainingLog) throws -> WorkoutSetDefaults? {
        guard let workout = log.active else { throw FileFormatError.message("Start a workout first.") }
        if let warmupNumber {
            guard warmupNumber > 0, warmupBaseKg.map({ $0.isFinite && (0...10_000).contains($0) }) ?? true else {
                throw FileFormatError.message("Choose a valid warm-up number and working weight.")
            }
            let load = log.warmupWorkingLoad(for: exercise, in: workout, entered: warmupBaseKg)
            let warmups = log.warmupTargets(for: exercise, load: load)
            guard warmups.indices.contains(warmupNumber - 1) else {
                throw FileFormatError.message("Enter a working weight or choose an available warm-up.")
            }
            let set = warmups[warmupNumber - 1]
            return .init(weightKg: set.weight, reps: set.reps, warmup: true)
        }
        return useSetDefaults == true ? workout.nextSetInput(for: exercise) : nil
    }
}

enum CoachSetLogging {
    static func read(_ action: CoachAction, log: TrainingLog) throws -> String {
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        guard privacy.workouts else { throw FileFormatError.message("Workout sharing is off in Coach settings.") }
        guard let workout = log.active else { throw FileFormatError.message("Start a workout first.") }
        let exercise = try action.activeSetExercise(in: log)
        let sets = workout.workingSets(for: exercise)
        var result: [String: ContextValue] = [
            "exercise": .string(exercise.name),
            "exerciseID": .string(exercise.exerciseID.uuidString),
            "placementID": .string(exercise.id),
            "slug": .string(exercise.slug),
            "workingSetsLogged": .number(Double(sets.count)),
            "warmupsLogged": .number(Double(workout.visibleSets(for: exercise).filter(\.isWarmup).count))
        ]
        if privacy.program || !sets.isEmpty {
            let next = workout.nextSetInput(for: exercise)
            result["nextSetValues"] = .object([
                "reps": next.reps.map { .number(Double($0)) } ?? .null,
                "weightKg": next.weightKg.map(ContextValue.number) ?? .null,
                "estimatedRIR": privacy.program ? (next.reps.map { .number(Double(exercise.estimatedRIR(completedReps: $0))) } ?? .null) : .null,
                "recommendedReps": privacy.program ? .number(Double(exercise.repRecommendation)) : .null,
                "warmup": .bool(next.warmup ?? false),
                "goodForm": .bool(next.goodForm ?? true)
            ])
        }
        if privacy.program {
            guard action.warmupBaseKg.map({ $0.isFinite && (0...10_000).contains($0) }) ?? true else {
                throw FileFormatError.message("Choose a valid working weight.")
            }
            func target(_ value: SetTargets) -> ContextValue {
                .object(["reps": .number(Double(value.reps)), "weightKg": value.weight.map(ContextValue.number) ?? .null])
            }
            result["remainingWorkingSets"] = .number(Double(max(0, exercise.sets - sets.count)))
            result["workingSuggestion"] = log.nextWorkingTarget(for: exercise, in: workout).map(target) ?? .null
            let load = log.warmupWorkingLoad(for: exercise, in: workout, entered: action.warmupBaseKg)
            result["warmups"] = .array(log.warmupTargets(for: exercise, load: load).map(target))
        }
        return String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
    }
}
