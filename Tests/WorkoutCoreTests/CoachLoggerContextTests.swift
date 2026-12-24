import Foundation
import Testing
@testable import WorkoutCore

@Test func loggerSuggestionIsScopedToTheActiveWorkoutAndWorkoutSharing() throws {
    let exercise = Exercise("Split squat", 3, 8, 12, perLeg: true)
    let program = Program(name: "Strength", steps: [
        TrainingSession(name: "Legs", focus: "Strength", exercises: [exercise])
    ])
    var log = TrainingLog(program: program)
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let active = try #require(log.active)
    let target = CoachLoggerTarget(workoutID: active.id, exerciseID: exercise.id)

    func selection(_ log: TrainingLog, target: CoachLoggerTarget,
                   programOnly: Bool = false) throws -> [String: Any]? {
        let context = try CoachContextBuilder.build(log, today: date, programOnly: programOnly, loggerTarget: target)
        let decoded = try JSONSerialization.jsonObject(with: Data(context.utf8))
        let object = try #require(decoded as? [String: Any])
        return object["loggerSelection"] as? [String: Any]
    }

    let sharedSelection = try selection(log, target: target)
    let shared = try #require(sharedSelection)
    let suggestion = try #require(shared["suggestedWorkingSet"] as? [String: Any])
    #expect(shared["placementID"] as? String == exercise.id)
    #expect(suggestion["number"] as? Int == 1)
    #expect(suggestion["reps"] as? Int == 8)
    #expect(try selection(log, target: target, programOnly: true) == nil)
    #expect(try selection(log, target: .init(workoutID: UUID(), exerciseID: exercise.id)) == nil)

    var privacy = CoachPrivacy()
    privacy.workouts = false
    log.coachPrivacy = privacy
    #expect(try selection(log, target: target) == nil)
}
