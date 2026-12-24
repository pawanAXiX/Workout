import Foundation

extension CoachAction {
    package func changingSetSuggestion(in original: TrainingLog, now: Date = .now) throws -> (TrainingLog, String) {
        let selectors = exercises ?? exercise.map { [$0] } ?? []
        guard !selectors.isEmpty, selectors.allSatisfy({ !Exercise.key($0).isEmpty || $0 == "*" }),
              enabled != false || (reps == nil && weightKg == nil),
              enabled == false || reps != nil || weightKg != nil,
              reps.map({ (1...999).contains($0) }) ?? true,
              weightKg.map({ $0.isFinite && (0...10_000).contains($0) }) ?? true else {
            throw FileFormatError.message("Choose an exercise and valid reps (1–999) or weight (0–10,000 kg), or clear the suggestion.")
        }
        var log = original
        var plan = try selectedProgram(in: log)
        let indices: [Int]
        if let workouts, !workouts.contains("*") {
            indices = try workouts.map { selector in
                let matches = plan.steps.indices.filter { plan.steps[$0].id.uuidString.caseInsensitiveCompare(selector) == .orderedSame || plan.steps[$0].name.caseInsensitiveCompare(selector) == .orderedSame }
                guard matches.count == 1, let index = matches.first else { throw FileFormatError.message("Choose each workout by exact name or ID.") }
                return index
            }
        } else {
            indices = try step.map { _ in [try selectedStep(in: plan)] } ?? Array(plan.steps.indices)
        }
        func matches(_ lift: Exercise) -> Bool { selectors.contains("*") || selectors.contains { lift.matchesIdentity($0) } }
        var matched = Set<String>()
        var changed = Set<String>()
        for index in indices {
            for liftIndex in plan.steps[index].exercises.indices {
                let lift = plan.steps[index].exercises[liftIndex]
                guard matches(lift) else { continue }
                for selector in selectors where selector != "*" && lift.matchesIdentity(selector) { matched.insert(selector) }
                updateSuggestion(&plan.steps[index].exercises[liftIndex], now: now)
                changed.insert(lift.id)
            }
        }
        var active = log.active
        if active?.programID == plan.id, var entry = active {
            for index in entry.session.exercises.indices {
                let lift = entry.session.exercises[index]
                if changed.contains(lift.id) || (step == nil && workouts == nil && matches(lift)) {
                    for selector in selectors where selector != "*" && lift.matchesIdentity(selector) { matched.insert(selector) }
                    updateSuggestion(&entry.session.exercises[index], now: now)
                    changed.insert(lift.id)
                    entry.record.touch(now)
                }
            }
            active = entry
        }
        guard selectors.allSatisfy({ $0 == "*" || matched.contains($0) }), !changed.isEmpty else { throw FileFormatError.message("Choose an exercise in the selected program or active workout.") }
        log.saveProgram(plan, on: now)
        log.active = active
        return (log, enabled == false ? "Restored automatic suggestions for \(changed.count) exercise placements." : "Saved working-set suggestions for \(changed.count) exercise placements.")
    }

    private func updateSuggestion(_ exercise: inout Exercise, now: Date) {
        if enabled == false {
            exercise.suggestionReps = nil
            exercise.suggestionWeightKg = nil
        } else {
            if let reps { exercise.suggestionReps = reps }
            if let weightKg { exercise.suggestionWeightKg = weightKg }
        }
        exercise.aiSuggestion = nil
        exercise.record.touch(now)
    }
}
