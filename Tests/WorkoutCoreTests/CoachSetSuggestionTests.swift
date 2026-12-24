import Foundation
import Testing
@testable import WorkoutCore

@Test func coachSetSuggestionUpdatesLoggerAndSurvivesRoundTrip() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let lift = try #require(log.active?.session.exercises.first)
    let action = try #require(LocalCoachTools.decode(["kind":"setSetSuggestion", "exercise":lift.id, "reps":8, "weightKg":40]))
    log = try action.applying(to: log, now: date).0
    let updated = try #require(log.active?.session.exercises.first)
    let target = try #require(log.progression(for: updated, deload: false).targets.first)
    #expect(target.reps == 8 && target.weight == 40)
    #expect(log.program.steps[0].exercises[0].suggestionWeightKg == 40)
    log = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    let restored = try #require(log.active?.session.exercises.first)
    #expect(log.progression(for: restored, deload: false).targets.first?.reps == 8)
    log = try CoachAction(kind: .setSetSuggestion, exercise: lift.id, enabled: false).applying(to: log, now: date).0
    let cleared = try #require(log.active?.session.exercises.first)
    #expect(cleared.suggestionReps == nil && cleared.suggestionWeightKg == nil)
    #expect(log.progression(for: cleared, deload: false).targets.first?.reps == cleared.low)
}

@Test func coachSetSuggestionRejectsInvalidValues() throws {
    let log = TrainingLog()
    let lift = try #require(log.program.steps.first?.exercises.first)
    #expect(throws: FileFormatError.self) { try CoachAction(kind: .setSetSuggestion, exercise: lift.id, reps: 0).applying(to: log) }
    #expect(throws: FileFormatError.self) { try CoachAction(kind: .setSetSuggestion, exercise: "Unknown", reps: 8).applying(to: log) }
}

@Test func coachSetSuggestionCanUpdateAllAndRejectUnknownSelectionAtomically() throws {
    let original = TrainingLog()
    let step = try #require(original.program.steps.first(where: { !$0.exercises.isEmpty }))
    let action = try #require(LocalCoachTools.decode(["kind":"setSetSuggestion", "exercises":["*"], "workouts":[step.id.uuidString], "reps":7]))
    let log = try action.applying(to: original).0
    let updated = try #require(log.program.steps.first(where: { $0.id == step.id }))
    #expect(updated.exercises.allSatisfy { $0.suggestionReps == 7 })
    let bad = try #require(LocalCoachTools.decode(["kind":"setSetSuggestion", "exercises":[step.exercises[0].id, "Unknown"], "reps":9]))
    #expect(throws: FileFormatError.self) { try bad.applying(to: original) }
    #expect(original.program.steps.first(where: { $0.id == step.id })?.exercises.first?.suggestionReps == nil)
}
