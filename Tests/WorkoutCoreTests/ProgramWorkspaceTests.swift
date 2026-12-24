import Foundation
import Testing

@testable import WorkoutCore

private func workspaceDate(_ day: Int) throws -> Date {
  try #require(DayKey.date(from: "2026-11-\(day)"))
}

@Test func programSwitchingRetainsEachSessionSetsNotesOverridesAndRest() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  try log.reconcileExerciseCatalog()
  let a = log.program.id
  let b = log.program.copy(named: "Second program")
  log.saveProgram(b, on: now)
  log.advance(on: now)
  let first = try #require(log.active)
  let lift = first.session.exercises[0]
  log.record(.init(reps: 8, weight: 40), for: lift.id, at: now)
  log.active?.note = "Retain my session"
  let firstSet = try #require(log.active?.sets[lift.id]?.first?.id)
  let deadline = log.restDeadline
  log.switchProgram(to: b.id, now: now)
  #expect(log.active == nil && log.restDeadline == nil)
  #expect(log.suspendedWorkouts?.first?.id == first.id)
  log.advance(on: now)
  let second = try #require(log.active)
  log.record(.init(reps: 10, weight: 20), for: second.session.exercises[0].id, at: now)
  log.switchProgram(to: a, now: now.addingTimeInterval(30))
  #expect(log.active?.id == first.id && log.active?.note == "Retain my session")
  #expect(log.active?.sets[lift.id]?.first?.id == firstSet)
  #expect(log.restDeadline == deadline)
  log.switchProgram(to: b.id, now: now.addingTimeInterval(1000))
  #expect(log.active?.id == second.id && log.active?.setCount == 1)
  #expect(log.restDeadline == nil)
  let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
  #expect(restored.unfinishedWorkouts.count == 2 && restored.isValid)
  #expect(restored.unfinishedWorkout(for: a)?.sets[lift.id]?.first?.id == firstSet)
}

@Test func programDayOverridesRemainIndependentAcrossSwitchesAndEdits() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  let a = log.program.id
  let b = log.program.copy(named: "Another")
  log.saveProgram(b, on: now)
  let changed = log.setOverride(on: now, step: 1, today: now)
  #expect(changed)
  log.switchProgram(to: b.id, now: now)
  #expect(log.dayPlanOverrides == nil)
  var edited = log.programs.first { $0.id == a }!
  edited.steps.swapAt(0, 1)
  log.saveProgram(edited, on: now)
  log.switchProgram(to: a, now: now)
  #expect(log.override(on: now)?.stepID == edited.steps[0].id)
  #expect(log.isValid)
}

@Test func sessionRemovalNeverMutatesThePlanAndAllowsAnEmptySession() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  log.advance(on: now)
  let original = try WorkoutFiles.json(log.program)
  let lift = try #require(log.active?.session.exercises.first)
  log.record(.init(reps: 8, weight: 40), for: lift.id, at: now)
  try log.removeSessionExercise(lift.id, now: now)
  #expect(log.active?.session.exercises.contains { $0.id == lift.id } == false)
  #expect(log.active?.sets[lift.id] == nil && log.restDeadline == nil)
  #expect(try WorkoutFiles.json(log.program) == original)
  for value in log.active!.session.exercises { try log.removeSessionExercise(value.id, now: now) }
  #expect(log.active?.session.exercises.isEmpty == true && log.isValid)
}

@Test func changingActiveWorkoutPreservesLoggedAndAnnotatedPlacementsWithoutChangingPlan() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  try log.reconcileExerciseCatalog()
  log.advance(on: now)
  let oldStepID = try #require(log.active?.session.id)
  let oldExercises = try #require(log.active?.session.exercises)
  let logged = oldExercises[0]
  log.record(.init(reps: 8, weight: 40), for: logged.id, at: now)
  if oldExercises.count > 1 { log.active?.session.exercises[1].note = "Keep this setup" }
  let annotated = oldExercises.count > 1 ? oldExercises[1] : nil
  let target = log.program.steps.first { $0.id != oldStepID && !$0.isRest }!
  let planBefore = try WorkoutFiles.json(log.program)
  let (changed, _) = try CoachAction(kind: .changeWorkout, step: target.name).applying(to: log, now: now)
  let active = try #require(changed.active)
  #expect(active.session.id == oldStepID)
  #expect(active.session.name == target.name)
  #expect(active.sets[logged.id]?.count == 1)
  #expect(active.session.exercises.contains { $0.id == logged.id })
  if let annotated { #expect(active.session.exercises.contains { $0.id == annotated.id && $0.note == "Keep this setup" }) }
  #expect(target.exercises.allSatisfy { exercise in active.session.exercises.contains { $0.exerciseID == exercise.exerciseID } })
  #expect(try WorkoutFiles.json(changed.program) == planBefore)
  #expect(changed.isValid)
}

@Test func programDeletionProtectsActiveAndLockedAndRetainsHistory() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  let a = log.program.id
  let b = log.program.copy(named: "Disposable")
  log.saveProgram(b, on: now)
  #expect(log.program.deletionLocked)
  #expect(throws: FileFormatError.self) { try log.deleteProgram(a, now: now) }
  try log.setProgramLock(b.id, locked: true, now: now)
  #expect(throws: FileFormatError.self) { try log.deleteProgram(b.id, now: now) }
  try log.setProgramLock(b.id, locked: false, now: now)
  log.switchProgram(to: b.id, now: now)
  log.advance(on: now)
  let lift = try #require(log.active?.session.exercises.first)
  log.record(.init(reps: 8, weight: 30), for: lift.id, at: now)
  log.finish(on: now)
  log.switchProgram(to: a, now: now)
  try log.deleteProgram(b.id, now: now)
  #expect(log.programs.first { $0.id == b.id }?.record.isDeleted == true)
  #expect(log.visibleHistory.count == 1 && log.visibleHistory[0].programID == b.id)
  #expect(log.isValid)
}

@Test func coachCanSwitchRemoveAndManageProgramsWithTheSameProtection() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  let a = log.program.id
  let b = log.program.copy(named: "Coach program")
  log.saveProgram(b, on: now)
  log.advance(on: now)
  let runningID = try #require(log.active?.id)
  log = try CoachAction(kind: .switchProgram, name: b.id.uuidString).applying(to: log, now: now).0
  #expect(log.active == nil && log.suspendedWorkouts?.first?.id == runningID)
  log = try CoachAction(kind: .switchProgram, name: a.uuidString).applying(to: log, now: now).0
  let lift = try #require(log.active?.session.exercises.first)
  log = try CoachAction(kind: .removeSessionExercise, exercise: lift.id).applying(to: log, now: now)
    .0
  #expect(log.active?.session.exercises.contains { $0.id == lift.id } == false)
  log = try CoachAction(kind: .setProgramLock, name: b.id.uuidString, enabled: true).applying(
    to: log, now: now
  ).0
  #expect(throws: FileFormatError.self) {
    try CoachAction(kind: .deleteProgram, name: b.id.uuidString).applying(to: log, now: now)
  }
  #expect(LocalCoachTools.decode(["kind": "removeSessionExercise", "exercise": lift.id]) != nil)
  #expect(
    LocalCoachTools.decode(["kind": "setProgramLock", "name": b.name, "enabled": true]) != nil)
  #expect(
    try LocalCoachTools.read(CoachAction(kind: .getProgramWorkspaces), from: log).contains(
      "deletionLocked"))
}

@Test func deletingAnInactiveProgramDiscardsOnlyItsParkedSession() throws {
  let now = try workspaceDate(23)
  var log = TrainingLog()
  let a = log.program.id
  let b = log.program.copy(named: "Paused program")
  log.saveProgram(b, on: now)
  log.switchProgram(to: b.id, now: now)
  log.advance(on: now)
  let running = try #require(log.active)
  log.record(.init(reps: 8, weight: 40), for: running.session.exercises[0].id, at: now)
  log.switchProgram(to: a, now: now)
  try log.deleteProgram(b.id, now: now)
  #expect(log.suspendedWorkouts == nil)
  #expect(log.program.id == a && log.isValid)
}
