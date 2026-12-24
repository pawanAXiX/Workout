import Foundation

extension TrainingLog {
    package var progressionMethod: ProgressionMethod {
        get { settings?.progressionMethod ?? .adaptive }
        set {
            var preferences = settings ?? ProjectionSettings()
            preferences.progressionMethod = newValue
            settings = preferences
        }
    }

    // A shared exercise is useful as a reference. Only the same prescription in
    // the same program slot can earn a rep or load increase.
    func adaptiveTargets(_ lift: Exercise, programID: UUID, stepID: UUID,
                         entry: WorkoutEntry?, deload: Bool) -> Progression {
        let matches = scopedProgressionMatches(for: lift, programID: programID, stepID: stepID,
            placementID: lift.id, exerciseID: lift.exerciseID, excluding: entry?.id)
            .filter { match in entry.map { match.entry.started < $0.started } ?? true }
        let exact = matches.filter {
            $0.entry.programID == programID && $0.entry.session.id == stepID && $0.lift.id == lift.id
        }
        let baseline = exact.first ?? matches.first
        let previous = baseline?.workingSets ?? []
        let inventory = selectedEquipmentProfile?.loadInventory
        let equipment = ExerciseEquipment.required(for: lift)
        let count = max(0, lift.sets)
        let manual = lift.suggestionReps != nil || lift.suggestionWeightKg != nil
        func bounded(_ reps: Int) -> Int { min(lift.high, max(lift.low, reps)) }
        func comparable(_ match: ScopedProgressionMatch) -> Bool {
            match.lift.sets == count && match.lift.low == lift.low && match.lift.high == lift.high
                && match.lift.perLeg == lift.perLeg && match.workingSets.count >= count
                && match.workingSets.allSatisfy { $0.goodForm && $0.reps >= lift.low }
        }
        var targets = (0..<count).map { index -> SetTargets in
            let prior = previous.indices.contains(index) ? previous[index] : nil
            let weight = prior?.weight ?? (prior == nil ? previous.last?.weight : nil)
            let reps = deload || exact.isEmpty ? lift.low : bounded(prior?.reps ?? lift.low)
            return SetTargets(reps: lift.suggestionReps ?? reps,
                weight: lift.suggestionWeightKg ?? (deload ? deloadWeight(from: weight, exercise: lift) : weight))
        }
        let weight = previous.first?.weight
        let uniform = previous.allSatisfy { $0.weight == weight }
        let recent = Array(exact.prefix(3))
        let totals = recent.map { $0.workingSets.reduce(0) { $0 + $1.reps } }
        let stalled = recent.count == 3 && recent.allSatisfy { match in
            comparable(match) && match.workingSets.allSatisfy { $0.weight == weight }
        } && totals[0] <= totals[1] && totals[1] <= totals[2]
        let fallback = exact.dropFirst().first { match in
            guard comparable(match), let candidate = match.workingSets.first?.weight,
                  let weight, candidate > 0, candidate < weight else { return false }
            return match.workingSets.allSatisfy { $0.weight == candidate }
        }
        var reason: String
        if manual {
            reason = "Your saved target takes priority."
        } else if deload {
            reason = "Deload week. Use a lighter load and leave 3–4 reps in reserve."
        } else if previous.isEmpty {
            reason = "Start at the bottom of your rep range with a comfortable load."
        } else if exact.isEmpty {
            reason = "Reference only. You logged this exercise in another session."
        } else if previous.count < count {
            reason = "Finish all planned sets before increasing the weight."
        } else if uniform, previous.contains(where: { $0.reps < lift.low || !$0.goodForm }),
                  let safe = fallback?.workingSets.first?.weight {
            targets = Array(repeating: SetTargets(reps: lift.low, weight: safe), count: count)
            reason = "The heavier set fell short. Return to your last successful lighter weight."
        } else if !previous.allSatisfy(\.goodForm) {
            reason = "Keep the load steady or go lighter to maintain good form."
        } else if !comparable(exact[0]) {
            reason = "Complete the current rep range on every set before progressing."
        } else if !uniform {
            reason = "Your loads varied. Repeat each set at its own weight."
        } else if previous.contains(where: { $0.reportedRIR == 0 }) {
            reason = "Keep this weight. Aim to finish with 1–2 reps in reserve."
        } else if let index = targets.indices.min(by: { targets[$0].reps < targets[$1].reps }),
                  targets[index].reps < lift.high {
            targets[index].reps += 1
            reason = "Add one rep to set \(index + 1). Keep the other sets steady."
        } else if let weight = previous.first?.weight, weight > 0 {
            let ready = previous.count == count && previous.allSatisfy {
                $0.reps >= lift.high && ($0.reportedRIR ?? 0) >= 1
            }
            if !ready {
                reason = "Hold this weight. Log at least 1 rep in reserve on every top-range set before increasing."
            } else if let next = (inventory ?? EquipmentLoadInventory()).nextLoad(after: weight, for: lift),
                      ExerciseEquipment.compatibility(lift, profile: selectedEquipmentProfile) != .unavailable {
                targets = Array(repeating: SetTargets(reps: lift.low, weight: next), count: count)
                reason = "All sets reached the top with reps in reserve. Try the next load and restart at \(lift.low) reps."
            } else {
                reason = "No available increase within 10%. Keep this load for now."
            }
        } else {
            reason = "Repeat these reps with control."
        }

        // Never escalate in response to a single live set. Preserve a lighter
        // choice and keep an unexpectedly difficult set from raising the next one.
        let live = entry?.workingSets(for: lift) ?? []
        if !manual, !deload, let last = live.last, live.count < count {
            for index in live.count..<count {
                if previous.isEmpty || last.weight == nil || (last.weight ?? 0) < (targets[index].weight ?? .infinity) {
                    targets[index].weight = last.weight
                }
                if previous.isEmpty { targets[index].reps = bounded(last.reps) }
                if last.reportedRIR == 0 {
                    targets[index].reps = min(targets[index].reps, bounded(last.reps - 1))
                }
                if !last.goodForm || last.reps < targets[index].reps {
                    targets[index].reps = min(targets[index].reps, bounded(last.reps))
                }
            }
            reason = last.goodForm && last.reportedRIR != 0 ? "Use the planned reps if comfortable. Keep the load controlled."
                                   : "Prioritize form. Rest or use a lighter weight."
        }
        if stalled && !manual && !deload && targets.first?.weight == weight {
            reason += " Three sessions without progress. Check recovery, sleep, meals and rest between sets before adding volume."
        }
        if let inventory, let equipment {
            var loads = [Double: Double]()
            for i in targets.indices {
                guard let requested = targets[i].weight else { continue }
                let load = loads[requested] ?? inventory.achievable(requested, equipment: equipment)
                loads[requested] = load
                targets[i].weight = load
                targets[i].loadUnavailable = load == nil
                targets[i].adjustedForEquipment = load != requested
            }
        }
        if !manual && !deload {
            for (index, logged) in live.prefix(count).enumerated() {
                targets[index] = SetTargets(reps: logged.reps, weight: logged.weight)
            }
        }
        return Progression(previous: previous, previousExercise: baseline?.lift.name,
                           previousHit: exact.first?.workingSets ?? [], previousHitExercise: exact.first?.lift.name,
                           targets: targets, message: reason)
    }
}
