import Foundation

package struct MuscleWorkload: Identifiable, Sendable {
    package var id: Muscle { muscle }
    package let muscle: Muscle
    package let sets: Int
    package let previousSets: Int
}

package struct RollingTrainingSummary: Sendable {
    package let workouts: Int
    package let workingSets: Int
    package let previousWorkingSets: Int
    package let volumeKg: Double
    package let muscles: [MuscleWorkload]
    package let trainingDays: Set<String>
    package let start: Date

    /// Seven local calendar days including today, through `date`, across all programs.
    package init(log: TrainingLog, date: Date = .now, calendar: Calendar = .current) {
        let windows = TrainingWeekWindows(log: log, date: date, calendar: calendar)
        start = windows.currentDates.lowerBound
        let entries = windows.currentEntries
        let previous = windows.previousEntries
        workouts = entries.count
        workingSets = entries.reduce(0) { $0 + $1.setCount }
        previousWorkingSets = previous.reduce(0) { $0 + $1.setCount }
        volumeKg = entries.reduce(0) { $0 + $1.volume }
        trainingDays = Set(entries.map { DayKey.string(from: $0.started, calendar: calendar) })
        func count(_ muscle: Muscle, in workouts: [WorkoutEntry]) -> Int {
            workouts.reduce(0) { total, entry in
                total + entry.session.exercises.filter { ExerciseCatalog.muscles(for: $0).contains(muscle) }
                    .reduce(0) { $0 + entry.workingSets(for: $1).count }
            }
        }
        muscles = Muscle.allCases.map { .init(muscle: $0, sets: count($0, in: entries), previousSets: count($0, in: previous)) }
    }
}
