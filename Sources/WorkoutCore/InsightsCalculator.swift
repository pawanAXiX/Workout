import Foundation

package struct VolumePoint: Identifiable, Sendable {
    package let id: UUID
    package let date: Date
    package let kg: Double
    package let bodyweightSets: Int
    package let isDeload: Bool
}

package struct WeekVolume: Identifiable, Sendable {
    package let date: Date
    package let kg: Double
    package let sessions: Int
    package let workingSets: Int
    package let deloadSessions: Int
    package var id: Date { date }
}

package struct ProgressPoint: Identifiable, Sendable {
    package let id: UUID
    package let date: Date
    package let estimatedMax: Double
    package let topWeight: Double
    package let reps: Int
}

package enum InsightsCalculator {
    package static func volumePerWorkout(_ sessions: [WorkoutEntry]) -> [VolumePoint] {
        sessions.filter { !$0.record.isDeleted && !$0.session.isRest && $0.completed != nil }
            .sorted { $0.started < $1.started }
            .map { entry in
                VolumePoint(id: entry.id, date: entry.started, kg: entry.volume,
                            bodyweightSets: entry.session.exercises.reduce(0) { count, lift in
                                count + entry.workingSets(for: lift).filter { $0.weight == nil }.count
                            }, isDeload: entry.isDeload)
            }
    }

    package static func volumePerWeek(_ sessions: [WorkoutEntry], calendar: Calendar = .current) -> [WeekVolume] {
        let entries = sessions.filter { !$0.record.isDeleted && !$0.session.isRest && $0.completed != nil }
        guard let first = entries.map(\.started).min(), let last = entries.map(\.started).max(),
              var day = calendar.dateInterval(of: .weekOfYear, for: first)?.start,
              let end = calendar.dateInterval(of: .weekOfYear, for: last)?.start else { return [] }
        let grouped = Dictionary(grouping: entries) {
            calendar.dateInterval(of: .weekOfYear, for: $0.started)?.start ?? calendar.startOfDay(for: $0.started)
        }
        var weeks: [WeekVolume] = []
        while day <= end {
            let rows = grouped[day, default: []]
            weeks.append(.init(date: day, kg: rows.reduce(0) { $0 + $1.volume }, sessions: rows.count,
                               workingSets: rows.reduce(0) { $0 + $1.setCount },
                               deloadSessions: rows.filter(\.isDeload).count))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: day), next > day else { break }
            day = next
        }
        return weeks
    }

    package static func weeklySessions(_ sessions: [WorkoutEntry], calendar: Calendar = .current) -> [WeekVolume] {
        volumePerWeek(sessions, calendar: calendar)
    }

    package static func exerciseProgress(_ sessions: [WorkoutEntry], exerciseName: String, exerciseID: UUID? = nil) -> [ProgressPoint] {
        let entries = sessions.filter { !$0.record.isDeleted && !$0.session.record.isDeleted && !$0.session.isRest && !$0.isDeload && $0.completed != nil }
        let identity: UUID
        if let exerciseID {
            identity = exerciseID
        } else {
            let ids = Set(entries.flatMap { $0.session.exercises }.filter {
                !$0.record.isDeleted && $0.matchesIdentity(exerciseName)
            }.map(\.exerciseID))
            guard ids.count == 1, let only = ids.first else { return [] }
            identity = only
        }
        return entries.sorted { $0.started < $1.started }.compactMap { entry in
            let lifts = entry.session.exercises.filter { !$0.record.isDeleted && $0.exerciseID == identity }
            let sets = lifts.flatMap { entry.workingSets(for: $0) }.filter { $0.estimatedMax != nil }
            guard let best = sets.compactMap(\.estimatedMax).max(),
                  let top = sets.max(by: {
                      if $0.weight == $1.weight { return $0.reps < $1.reps }
                      return ($0.weight ?? 0) < ($1.weight ?? 0)
                  }), let weight = top.weight else { return nil }
            return ProgressPoint(id: entry.id, date: entry.started, estimatedMax: best, topWeight: weight, reps: top.reps)
        }
    }

    package static func liftNames(_ sessions: [WorkoutEntry], definitions: [ExerciseDefinition] = []) -> [String] {
        liftOptions(sessions, definitions: definitions).map(\.name)
    }

    package struct LiftOption: Sendable, Identifiable {
        package let id: UUID
        package let name: String
    }

    package static func liftOptions(_ sessions: [WorkoutEntry], definitions: [ExerciseDefinition] = []) -> [LiftOption] {
        var seen: Set<UUID> = []
        let names = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0.name) })
        return sessions.filter { !$0.record.isDeleted && !$0.session.record.isDeleted && !$0.isDeload && !$0.session.isRest && $0.completed != nil }.sorted { $0.started > $1.started }.flatMap { entry in
            entry.session.exercises.filter { !$0.record.isDeleted && !entry.workingSets(for: $0).isEmpty }
        }.filter { seen.insert($0.exerciseID).inserted }.map { LiftOption(id: $0.exerciseID, name: names[$0.exerciseID] ?? $0.name) }
    }

    package static func projectedWeeklySessions(_ log: TrainingLog, from date: Date, calendar: Calendar = .current) -> Int {
        log.project(from: date, days: 7, calendar: calendar).filter { day in
            if case let .step(index) = day.kind { return !log.program.steps[index].isRest }
            return false
        }.count
    }

    package static func bodyTrend(_ measurements: [BodyMetric], kind: BodyMetricKind) -> [BodyMetric] {
        measurements.filter { !$0.record.isDeleted && $0.kind == kind }.sorted { $0.date < $1.date }
    }
}
