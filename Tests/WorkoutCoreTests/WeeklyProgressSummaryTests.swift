import Foundation
import Testing
@testable import WorkoutCore

@Test func weeklyProgressUsesAdjacentLocalDatesAcrossDaylightSaving() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
    func date(_ month: Int, _ day: Int, hour: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }
    let lift = Exercise("Split squat", 3, 6, 10, perLeg: true)
    let session = TrainingSession(name: "Legs", focus: "Strength", exercises: [lift])
    let program = Program(name: "Progress", steps: [session])
    var log = TrainingLog(program: program)
    func workout(_ start: Date, programID: UUID? = nil) -> WorkoutEntry {
        var entry = WorkoutEntry(programID: programID ?? program.id, step: 0, cycle: 0, started: start, session: session)
        entry.completed = start.addingTimeInterval(60)
        var deletedSet = WorkingSet(reps: 8, weight: 30)
        deletedSet.record.isDeleted = true
        entry.sets[lift.id] = [
            .init(reps: 8, weight: 20),
            .init(reps: 6, weight: nil),
            .init(reps: 10, weight: 10, isWarmup: true),
            deletedSet
        ]
        return entry
    }
    // This date starts at 01:00 locally, but the preceding dates start at midnight.
    let today = try date(9, 6, hour: 12)
    var deleted = workout(try date(9, 2))
    deleted.record.isDeleted = true
    var rest = workout(try date(9, 3))
    rest.session.isRest = true
    var draft = workout(try date(9, 4))
    draft.completed = nil
    var stillInProgress = workout(try date(9, 6, hour: 8))
    stillInProgress.completed = today.addingTimeInterval(60)
    log.history = [
        workout(try date(8, 23)), workout(try date(8, 24)), workout(try date(8, 30, hour: 23)),
        workout(try date(8, 31), programID: UUID()), workout(try date(9, 6, hour: 8)),
        workout(try date(9, 6, hour: 18)), deleted, rest, draft, stillInProgress
    ]

    let summary = WeeklyProgressSummary(log: log, date: today, calendar: calendar)
    let currentDates = try date(8, 31)...date(9, 6, hour: 1)
    let previousDates = try date(8, 24)...date(8, 30)
    #expect(summary.current.dates == currentDates)
    #expect(summary.previous.dates == previousDates)
    for period in [summary.current, summary.previous] {
        #expect(period.workouts == 2)
        #expect(period.workingSets == 4)
        #expect(period.weightedSets == 2)
        #expect(period.weightedVolumeKg == 640)
    }
}

@Test func weeklyProgressDistinguishesMissingWorkoutsFromUnweightedTraining() throws {
    let calendar = Calendar(identifier: .gregorian)
    let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12)))
    let lift = Exercise("Push-up", 3, 6, 10)
    let session = TrainingSession(name: "Upper", focus: "Strength", exercises: [lift])
    let program = Program(name: "Progress", steps: [session])
    var log = TrainingLog(program: program)

    let empty = WeeklyProgressSummary(log: log, date: today, calendar: calendar)
    #expect(empty.current.workouts == 0 && empty.previous.workouts == 0)
    #expect(empty.current.weightedVolumeKg == nil && empty.previous.weightedVolumeKg == nil)

    var bodyweight = WorkoutEntry(programID: program.id, step: 0, cycle: 0,
                                  started: today.addingTimeInterval(-60), session: session)
    bodyweight.completed = today
    bodyweight.sets[lift.id] = [.init(reps: 8, weight: nil)]
    log.history = [bodyweight]

    let sparse = WeeklyProgressSummary(log: log, date: today, calendar: calendar)
    #expect(sparse.current.workouts == 1 && sparse.current.workingSets == 1)
    #expect(sparse.current.weightedSets == 0 && sparse.current.weightedVolumeKg == nil)
    #expect(sparse.previous.workouts == 0 && sparse.previous.workingSets == 0)
    #expect(sparse.previous.weightedVolumeKg == nil)
}
