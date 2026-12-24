import Foundation

package struct ProgramHealthMap: Sendable {
    package struct Group: Identifiable, Sendable {
        package var id: Muscle { muscle }
        package let muscle: Muscle
        package let plannedSets: Int
        package let plannedSessions: Int
        package let loggedSets: Int
        package let loggedSessions: Int
        package let previousSets: Int
    }
    package let groups: [Group]
    package let workouts: Int
    package let days: Int
    package let energy: Double?
    package let previousEnergy: Double?
    package let soreness: Double?
    package let previousSoreness: Double?
    package let energyCount: Int
    package let sorenessCount: Int

    package init(log: TrainingLog, date: Date = .now, calendar: Calendar = .current) {
        let windows = TrainingWeekWindows(log: log, date: date, calendar: calendar)
        let program = log.program
        let current = windows.currentEntries.filter { $0.programID == program.id }
        let previous = windows.previousEntries.filter { $0.programID == program.id }
        workouts = current.count
        days = Set(current.map { calendar.startOfDay(for: $0.started) }).count
        func average(_ values: [Int]) -> Double? {
            values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
        }
        let energies = current.compactMap(\.energy), aches = current.compactMap(\.soreness)
        energy = average(energies); energyCount = energies.count
        soreness = average(aches); sorenessCount = aches.count
        previousEnergy = average(previous.compactMap(\.energy))
        previousSoreness = average(previous.compactMap(\.soreness))
        func counts(_ muscle: Muscle, _ entries: [WorkoutEntry]) -> (Int, Int) {
            let counts = entries.map { entry in
                entry.session.exercises.filter { ExerciseCatalog.muscles(for: $0).contains(muscle) }
                    .reduce(0) { $0 + entry.workingSets(for: $1).count }
            }
            return (counts.reduce(0, +), counts.filter { $0 > 0 }.count)
        }
        groups = Muscle.allCases.map { muscle in
            let planned = program.steps.filter { !$0.isRest }.map { session in
                session.exercises.filter { $0.isOptional != true && ExerciseCatalog.muscles(for: $0).contains(muscle) }.reduce(0) { $0 + $1.sets }
            }
            let actual = counts(muscle, current)
            return Group(muscle: muscle, plannedSets: planned.reduce(0, +), plannedSessions: planned.filter { $0 > 0 }.count,
                         loggedSets: actual.0, loggedSessions: actual.1, previousSets: counts(muscle, previous).0)
        }
    }
}
