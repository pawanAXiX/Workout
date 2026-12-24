import Foundation
import Testing
@testable import WorkoutCore

private func activeSetFixture() throws -> (TrainingLog, Exercise, WorkingSet) {
    let exercise = Exercise("Bench press", 3, 8, 12, compound: true, muscles: [.chest])
    var log = TrainingLog(program: Program(name: "Training", steps: [.init(name: "Upper", focus: "Strength", exercises: [exercise])]))
    let date = Date(timeIntervalSince1970: 1_795_435_200)
    log.active = WorkoutEntry(programID: log.program.id, step: 0, cycle: 0, started: date, session: log.program.steps[0])
    for reps in [8, 9, 10] { log.record(WorkingSet(reps: reps, weight: 40), for: exercise.id, at: date) }
    let entry = try #require(log.active)
    return (log, exercise, try #require(entry.visibleSets(for: exercise).first))
}

@Test func correctingAnEarlierActiveSetPreservesOtherSetsTimerAndCycle() throws {
    var (log, exercise, first) = try activeSetFixture()
    let before = try #require(log.active)
    let remaining = try WorkoutFiles.json(Array(before.visibleSets(for: exercise).dropFirst()))
    let deadline = Date.now.addingTimeInterval(80)
    log.restDeadline = deadline
    let pointer = log.state.pointer
    try log.editActiveSet(workoutID: before.id, exerciseID: exercise.id, setID: first.id,
                          expectedRevision: first.record.updatedAt, reps: 11, weight: 42.5, warmup: false, goodForm: false)
    let after = try #require(log.active)
    let edited = try #require(after.visibleSets(for: exercise).first)
    #expect(edited.id == first.id && edited.reps == 11 && edited.weight == 42.5 && !edited.goodForm)
    #expect(edited.rir == 1 && edited.recommendedReps == 12)
    #expect(try WorkoutFiles.json(Array(after.visibleSets(for: exercise).dropFirst())) == remaining)
    #expect(log.restDeadline == deadline && log.state.pointer == pointer && log.history.isEmpty)
}

@Test func activeSetEditsRejectStaleAndInvalidTargetsWithoutMutation() throws {
    var (log, exercise, first) = try activeSetFixture()
    let workout = try #require(log.active)
    let original = try WorkoutFiles.json(log)
    #expect(throws: (any Error).self) {
        try log.editActiveSet(workoutID: workout.id, exerciseID: exercise.id, setID: first.id,
                              expectedRevision: first.record.updatedAt.addingTimeInterval(-1), reps: 12, weight: 40, warmup: false, goodForm: true)
    }
    #expect(throws: (any Error).self) {
        try log.editActiveSet(workoutID: UUID(), exerciseID: exercise.id, setID: first.id,
                              expectedRevision: first.record.updatedAt, reps: 12, weight: 40, warmup: false, goodForm: true)
    }
    #expect(throws: (any Error).self) {
        try log.editActiveSet(workoutID: workout.id, exerciseID: exercise.id, setID: first.id,
                              expectedRevision: first.record.updatedAt, reps: 12, weight: .infinity, warmup: false, goodForm: true)
    }
    #expect(try WorkoutFiles.json(log) == original)
}

@Test func correctedWarmupsHaveNoRIRAndKeepTheirIdentity() throws {
    var (log, exercise, first) = try activeSetFixture()
    let id = try #require(log.active?.id)
    try log.editActiveSet(workoutID: id, exerciseID: exercise.id, setID: first.id,
                          expectedRevision: first.record.updatedAt, reps: 6, weight: 20, warmup: true, goodForm: true)
    let set = try #require(log.active?.visibleSets(for: exercise).first)
    #expect(set.id == first.id && set.isWarmup && set.rir == nil && set.recommendedReps == nil)
}

@Test func setInputIdentifiesTheFailingFieldAndAcceptsOptionalWeight() {
    #expect(WorkoutSetInput(reps: " 12 ", weight: "").isValid)
    #expect(WorkoutSetInput(reps: "10.5", weight: "40").repsError != nil)
    #expect(WorkoutSetInput(reps: "0", weight: "40").repsError != nil)
    #expect(WorkoutSetInput(reps: "10", weight: "-1").weightError != nil)
    #expect(WorkoutSetInput(reps: "10", weight: "nan").weightError != nil)
    #expect(WorkoutSetInput(reps: "10", weight: "42,5").parsedWeight == 42.5)
}
