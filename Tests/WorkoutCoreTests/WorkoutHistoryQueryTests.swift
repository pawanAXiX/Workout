import Foundation
import Testing
@testable import WorkoutCore

@Test func historySearchCombinesProgramDateAndRecordedExerciseNames() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let date = Date(timeIntervalSince1970: 1_795_435_200)
    let followingDay = calendar.date(byAdding: .day, value: 1, to: date)!
    let program = UUID()
    let lifting = TrainingSession(name: "Upper Body", focus: "", exercises: [.init("Incline Press", 3, 8, 10)])
    let rest = TrainingSession(name: "Recovery", focus: "", exercises: [])
    let match = WorkoutEntry(programID: program, step: 0, cycle: 1, started: date, session: lifting)
    let otherProgram = WorkoutEntry(programID: UUID(), step: 0, cycle: 1, started: date, session: lifting)
    let otherDate = WorkoutEntry(programID: program, step: 0, cycle: 1, started: followingDay, session: lifting)
    let recovery = WorkoutEntry(programID: program, step: 1, cycle: 1, started: date, session: rest)
    let entries = [otherProgram, match, recovery, otherDate]
    let search = WorkoutHistoryQuery(search: "  incline ", day: date, programID: program, kind: .workouts)

    #expect(search.matching(entries, calendar: calendar).map(\.id) == [match.id])
    #expect(WorkoutHistoryQuery(programID: program, kind: .recovery).matching(entries).map(\.id) == [recovery.id])
    #expect(WorkoutHistoryQuery(exactWorkoutName: "upper body").matching(entries).first?.id == otherDate.id)
}
