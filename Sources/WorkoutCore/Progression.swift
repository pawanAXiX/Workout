import Foundation

package struct SetTargets: Sendable {
    package var reps: Int
    package var weight: Double?
}

package struct Progression: Sendable {
    package let previous: [WorkingSet]
    package let previousExercise: String?
    package let targets: [SetTargets]
    package let message: String?
}

package struct MuscleTraining: Identifiable, Sendable {
    package let muscle: Muscle
    package let sessions: Int
    package let sets: Int
    package var id: Muscle { muscle }
}

package struct PersonalRecord: Identifiable, Sendable {
    package let exercise: String
    package let set: WorkingSet
    package let date: Date
    package let estimatedMax: Double
    package let isLatestBest: Bool
    package var id: UUID { self.set.id }
}

extension TrainingLog {
    package func progression(for exercise: Exercise, deload: Bool) -> Progression {
        let entries = visibleHistory.reversed().filter { !$0.isDeload && !$0.session.isRest }
        var keys = exercise.keys
        var identities: Set<UUID> = [exercise.exerciseID]
        var changed = true
        let known = programs.flatMap(\.steps).flatMap(\.exercises) + entries.flatMap { $0.session.exercises }
        while changed {
            let count = keys.count
            for lift in known where identities.contains(lift.exerciseID) || !keys.isDisjoint(with: lift.keys) {
                keys.formUnion(lift.keys)
                identities.insert(lift.exerciseID)
            }
            changed = keys.count != count
        }

        for entry in entries {
            let matches = entry.session.exercises.filter { (identities.contains($0.exerciseID) || !keys.isDisjoint(with: $0.keys)) && !entry.workingSets(for: $0).isEmpty }
            guard let lift = matches.first(where: { Exercise.key($0.name) == Exercise.key(exercise.name) }) ?? matches.first else { continue }
            let previous = entry.workingSets(for: lift)
            let sameLift = lift.exerciseID == exercise.exerciseID
            let passed = sameLift && previous.count >= lift.sets &&
                previous.allSatisfy { $0.reps >= max(lift.high, exercise.high) && $0.goodForm }
            let uniform = previous.first?.weight.map { weight in previous.allSatisfy { $0.weight == weight } } ?? false
            let raise = passed && uniform && (previous.first?.weight ?? 0) > 0
            let targets = (0..<exercise.sets).map { index in
                let prior = previous[min(index, previous.count - 1)]
                let weight: Double?
                if !sameLift { weight = nil }
                else if deload { weight = prior.weight.map { ($0 * 1.6).rounded(.down) / 2 } }
                else if raise { weight = prior.weight.map { min(10_000, $0 + 2.5) } }
                else { weight = prior.weight }
                let reps = (raise || deload || !sameLift) ? exercise.low : min(exercise.high, max(exercise.low, prior.reps + 1))
                return SetTargets(reps: reps, weight: weight)
            }
            let reps = targets.map { String($0.reps) }.joined(separator: ", ")
            let message: String
            if !sameLift {
                message = "Last linked lift was \(lift.name). Choose a starting weight for this movement."
            } else if deload {
                message = "Deload week. Aim for about 80% of your last working weight."
            } else if raise {
                message = "All sets reached the top with good form. Try a small increase and build reps back from \(exercise.low)."
            } else if passed {
                message = "You reached the rep target. Choose a small increase when your equipment allows it."
            } else {
                message = "Keep the same weight and aim for \(reps) reps with good form."
            }
            return Progression(previous: previous, previousExercise: lift.name, targets: targets, message: message)
        }
        return Progression(previous: [], previousExercise: nil,
                           targets: Array(repeating: .init(reps: exercise.low, weight: nil), count: exercise.sets),
                           message: deload ? "Deload week. Choose a lighter working weight." : nil)
    }

    package func warmupTargets(for exercise: Exercise, load: Double?) -> [SetTargets] {
        guard exercise.category == .compound, let load, load > 0 else { return [] }
        return [(0.4, 8), (0.6, 5), (0.75, 3)].map { fraction, reps in
            SetTargets(reps: reps, weight: (load * fraction * 2).rounded(.down) / 2)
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
        var best: [String: PersonalRecord] = [:]
        let workouts = visibleHistory.filter { !$0.session.isRest && !$0.isDeload }.sorted { $0.started < $1.started }
        for entry in workouts {
            for lift in entry.session.exercises {
                let key = lift.exerciseID.uuidString
                for set in entry.workingSets(for: lift) {
                    guard let max = set.estimatedMax, max > (best[key]?.estimatedMax ?? 0) else { continue }
                    best[key] = PersonalRecord(exercise: definition(matching: lift.exerciseID.uuidString)?.name ?? lift.name, set: set, date: entry.started,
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
