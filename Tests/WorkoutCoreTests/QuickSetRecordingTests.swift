import Foundation
import Testing
@testable import WorkoutCore

@Test func quickSetRepeatedDeliveryAndStaleExpectedSetDoNotAdvanceTheWorkout() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let workout = try #require(log.active)
    let exercise = try #require(workout.recommendedNextExercise)
    let issuedAt = workout.quickSetTargetRevision(for: exercise)
    let commandSet = WorkingSet(reps: 8, weight: 40)
    let secondTap = WorkingSet(reps: 8, weight: 40)

    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: nil, issuedAt: issuedAt, at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(commandSet, sessionID: UUID(), exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .recorded)
    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .alreadyLogged)
    #expect(log.recordQuickSet(secondTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .alreadyLogged)
    #expect(log.recordQuickSet(secondTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 3, issuedAt: issuedAt, at: date) == .refreshNeeded)
    #expect(log.active?.workingSets(for: exercise).map(\.id) == [commandSet.id])
    log.finish(on: date)
    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .alreadyLogged)
    #expect(log.active == nil)
}

@Test func quickSetReplayCannotRestoreAnUndoneSetOrTargetTheWrongLift() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let workout = try #require(log.active)
    let exercise = try #require(workout.recommendedNextExercise)
    let other = try #require(workout.session.exercises.first { $0.id != exercise.id })
    let issuedAt = workout.quickSetTargetRevision(for: exercise)
    let commandSet = WorkingSet(reps: 8, weight: nil)

    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: other.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .recorded)
    log.undoSet(for: exercise.id)
    #expect(log.recordQuickSet(commandSet, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: issuedAt, at: date) == .refreshNeeded)
    #expect(log.active?.workingSets(for: exercise).isEmpty == true)
}

@Test func quickSetRequiresAPostUndoSnapshotWhenTheOrdinalReopens() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let workout = try #require(log.active)
    let exercise = try #require(workout.recommendedNextExercise)
    let preUndoRevision = workout.quickSetTargetRevision(for: exercise)
    let firstTap = WorkingSet(reps: 8, weight: 40)
    let secondTap = WorkingSet(reps: 8, weight: 40)

    #expect(log.recordQuickSet(firstTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, targetRevision: preUndoRevision,
                               at: date) == .recorded)
    log.undoSet(for: exercise.id)
    let postUndoRevision = try #require(log.active).quickSetTargetRevision(for: exercise)
    #expect(postUndoRevision > preUndoRevision)
    #expect(log.recordQuickSet(secondTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(secondTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: postUndoRevision.addingTimeInterval(30),
                               targetRevision: preUndoRevision, at: date) == .refreshNeeded)

    // A fresh revision is enough even if the Watch clock is behind the phone.
    let freshTap = WorkingSet(reps: 7, weight: 40)
    #expect(log.recordQuickSet(freshTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, targetRevision: postUndoRevision,
                               at: date) == .recorded)
    #expect(log.active?.workingSets(for: exercise).map(\.id) == [freshTap.id])
}

@Test func quickSetRequiresARefreshedTargetAfterSwappingTheLiftInPlace() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let workout = try #require(log.active)
    let exercise = try #require(workout.recommendedNextExercise)
    let beforeSwap = workout.quickSetTargetRevision(for: exercise)
    let replacement = Exercise("Neutral-Grip Cable Press", 3, 8, 12)
    let didSwap = log.swap(exercise.id, with: replacement, permanently: false)
    try #require(didSwap)
    let current = try #require(log.active)
    let swapped = try #require(current.recommendedNextExercise)
    #expect(swapped.id == exercise.id)
    #expect(swapped.name == replacement.name)
    let afterSwap = current.quickSetTargetRevision(for: swapped)
    let set = WorkingSet(reps: 8, weight: 40)

    #expect(log.recordQuickSet(set, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: .distantPast, targetRevision: beforeSwap,
                               at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(set, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: .distantPast, targetRevision: afterSwap,
                               at: date) == .recorded)
}

@Test func quickSetRefreshesWhenAnEditTurnsTheWorkingSetIntoAWarmup() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let workout = try #require(log.active)
    let exercise = try #require(workout.recommendedNextExercise)
    let beforeAnythingLogged = workout.quickSetTargetRevision(for: exercise)
    let firstTap = WorkingSet(reps: 8, weight: 40)
    #expect(log.recordQuickSet(firstTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, targetRevision: beforeAnythingLogged,
                               at: date) == .recorded)
    let working = try #require(log.active?.workingSets(for: exercise).first)
    let editedAt = working.record.updatedAt.addingTimeInterval(1)
    try log.editActiveSet(workoutID: workout.id, exerciseID: exercise.id, setID: working.id,
                          expectedRevision: working.record.updatedAt, reps: working.reps, weight: working.weight,
                          warmup: true, goodForm: true, now: editedAt)
    let secondTap = WorkingSet(reps: 8, weight: 40)
    let afterWarmupEdit = try #require(log.active).quickSetTargetRevision(for: exercise)

    #expect(log.recordQuickSet(firstTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, targetRevision: beforeAnythingLogged,
                               at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(secondTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, targetRevision: beforeAnythingLogged,
                               at: date) == .refreshNeeded)
    #expect(log.recordQuickSet(secondTap, sessionID: workout.id, exerciseID: exercise.id,
                               expectedSet: 1, issuedAt: date, targetRevision: afterWarmupEdit,
                               at: date) == .recorded)
    #expect(log.active?.workingSets(for: exercise).map(\.id) == [secondTap.id])
}
