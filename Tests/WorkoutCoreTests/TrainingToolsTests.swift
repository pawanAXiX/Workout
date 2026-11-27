import Foundation
import Testing

@testable import WorkoutCore

@Test func plateCalculatorUsesExactMinimalCombinationsAndNeverRoundsUp() throws {
  var preferences = PlatePreferences()
  let standard = try PlateCalculator.calculate(totalKg: 80, preferences: preferences)
  #expect(standard.isExact)
  #expect(standard.perSide == [25, 5])
  preferences.platesKg = [4, 3]
  let nonGreedy = try PlateCalculator.calculate(totalKg: 32, preferences: preferences)
  #expect(nonGreedy.perSide == [3, 3])
  let lower = try PlateCalculator.calculate(totalKg: 33, preferences: preferences)
  #expect(!lower.isExact && lower.loadedKg == 32 && lower.differenceKg == 1)
  #expect(try PlateCalculator.calculate(totalKg: 20, preferences: preferences).perSide.isEmpty)
  for requested in stride(from: 20.0, through: 60.0, by: 0.5) {
    let result = try PlateCalculator.calculate(totalKg: requested, preferences: preferences)
    #expect(result.loadedKg <= requested)
    #expect(result.loadedKg == preferences.barKg + 2 * result.perSide.reduce(0, +))
    #expect(result.perSide.allSatisfy(preferences.platesKg.contains))
  }
}

@Test func plateCalculatorRejectsInvalidInputsAndHandlesFractionalPlates() throws {
  var preferences = PlatePreferences()
  #expect(throws: FileFormatError.self) {
    try PlateCalculator.calculate(totalKg: 10, preferences: preferences)
  }
  #expect(throws: FileFormatError.self) {
    try PlateCalculator.calculate(totalKg: Double.nan, preferences: preferences)
  }
  preferences.platesKg = [0.1]
  let result = try PlateCalculator.calculate(totalKg: 26.6, preferences: preferences)
  #expect(result.isExact && abs(result.loadedKg - 26.6) < 0.00001)
  preferences.platesKg = [0]
  #expect(!preferences.isValid)
  #expect(throws: FileFormatError.self) {
    try PlateCalculator.calculate(totalKg: 30, preferences: preferences)
  }
  preferences.platesKg = [2.5, 2.5]
  #expect(!preferences.isValid)
}

@Test func coachNotesAndRestPreferencesShareTheNormalRecordingPath() throws {
  let date = try #require(DayKey.date(from: "2026-11-23"))
  var log = TrainingLog()
  try log.reconcileExerciseCatalog()
  log.advance(on: date)
  let lift = try #require(log.active?.session.exercises.first)
  log = try CoachAction(
    kind: .setExerciseNote, exercise: lift.id, permanent: true,
    note: "Set bench angle before starting"
  ).applying(to: log, now: date).0
  #expect(log.active?.session.exercises[0].note == "Set bench angle before starting")
  #expect(log.program.steps[0].exercises[0].note == "Set bench angle before starting")
  log = try CoachAction(kind: .setWorkoutNote, note: "Felt focused").applying(to: log, now: date).0
  log = try CoachAction(
    kind: .setAutomaticRest, exercise: lift.exerciseID.uuidString, permanent: true, enabled: false
  ).applying(to: log, now: date).0
  log.record(.init(reps: 8, weight: 40), for: lift.id, at: date)
  #expect(log.active?.sets[lift.id]?.count == 1 && log.restDeadline == nil)
  #expect(log.program.steps[0].exercises[0].automaticRest == false)
  log = try CoachAction(kind: .setAutomaticRest, exercise: lift.id, enabled: true).applying(
    to: log, now: date
  ).0
  log.record(.init(reps: 8, weight: 40), for: lift.id, at: date)
  #expect(log.restDeadline != nil)
  log.finish(on: date)
  let saved = try #require(log.visibleHistory.last)
  #expect(saved.note == "Felt focused")
  #expect(saved.session.exercises[0].note == "Set bench angle before starting")
  log = try CoachAction(kind: .setWorkoutNote, entryID: saved.id, note: "Updated history note")
    .applying(to: log).0
  #expect(log.visibleHistory.last?.note == "Updated history note")
  let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
  #expect(
    restored.visibleHistory.last?.session.exercises[0].note == saved.session.exercises[0].note)
  #expect(restored.isValid)
}

@Test func coachingPreferencesRespectPrivacyAndDoNotRewritePrograms() throws {
  var log = TrainingLog()
  let before = try WorkoutFiles.json(log.program)
  log = try CoachAction(
    kind: .setTrainingPreferences, trainingGoal: .strength, experience: .beginner,
    equipment: [.dumbbells, .bodyweight], durationMinutes: 45
  ).applying(to: log).0
  #expect(try WorkoutFiles.json(log.program) == before)
  #expect(log.settings?.trainingPreferences?.durationMinutes == 45)
  let context = try CoachContextBuilder.build(log)
  #expect(context.contains("trainingPreferences") && context.contains("Dumbbells"))
  var privacy = CoachPrivacy()
  privacy.program = false
  log.coachPrivacy = privacy
  #expect(!(try CoachContextBuilder.build(log)).contains("trainingPreferences"))
  #expect(throws: FileFormatError.self) {
    try CoachAction(kind: .setTrainingPreferences, equipment: [], durationMinutes: 0).applying(
      to: log)
  }
}

@Test func newCoachToolSchemasAndReadPermissionsAreEnforced() throws {
  let calls: [[String: Any]] = [
    ["kind": "getPlatePlan", "weightKg": 80],
    ["kind": "setPlatePreferences", "barKg": 15, "platesKg": [20, 10, 5, 2.5]],
    ["kind": "setTrainingPreferences", "trainingGoal": "Build strength", "durationMinutes": 45],
    ["kind": "setWorkoutNote", "note": "Good session"],
    ["kind": "setExerciseNote", "exercise": "bench", "note": "Pause briefly"],
    ["kind": "setAutomaticRest", "exercise": "bench", "enabled": false],
    ["kind": "getWorkoutRecap"],
  ]
  for call in calls { #expect(LocalCoachTools.decode(call) != nil) }
  #expect(
    LocalCoachTools.decode(["kind": "setTrainingPreferences", "apiKey": "not-allowed"]) == nil)
  #expect(LocalCoachTools.decode(["kind": "setExerciseNote", "exercise": "bench"]) == nil)
  let log = TrainingLog()
  let plan = try LocalCoachTools.read(CoachAction(kind: .getPlatePlan, weightKg: 80), from: log)
  #expect(plan.contains("platesPerSideKg") && plan.contains("loadedKg"))
  var privateLog = log
  var privacy = CoachPrivacy()
  privacy.workouts = false
  privateLog.coachPrivacy = privacy
  #expect(throws: FileFormatError.self) {
    try LocalCoachTools.read(CoachAction(kind: .getWorkoutRecap), from: privateLog)
  }
  #expect(CoachNavigation.command("Open plate calculator")?.screen == .plateCalculator)
  #expect(CoachNavigation.command("Open training preferences")?.screen == .trainingPreferences)
}

@Test func workoutRecapUsesHistoricalBaselinesAndExcludesWarmupsAndDeloads() throws {
  let date = try #require(DayKey.date(from: "2026-11-23"))
  var log = TrainingLog()
  try log.reconcileExerciseCatalog()
  let session = log.program.steps[0]
  let lift = session.exercises[0]
  var old = WorkoutEntry(
    programID: log.program.id, step: 0, cycle: 0, started: date, session: session)
  old.sets[lift.id] = [.init(reps: 8, weight: 40)]
  old.completed = date.addingTimeInterval(600)
  log.history = [old]
  var current = WorkoutEntry(
    programID: log.program.id, step: 0, cycle: 1, started: date.addingTimeInterval(86400),
    session: session)
  current.sets[lift.id] = [.init(reps: 8, weight: 100, isWarmup: true), .init(reps: 8, weight: 45)]
  current.completed = current.started.addingTimeInterval(1800)
  let recap = WorkoutRecap(entry: current, log: log)
  #expect(recap.sets == 1 && recap.volumeKg == 360 && recap.durationMinutes == 30)
  #expect(recap.bestExerciseNames == [lift.name])
  log.history.append(current)
  #expect(WorkoutRecap(entry: current, log: log).bestExerciseNames == [lift.name])
  let firstSession = WorkoutRecap(entry: old, log: TrainingLog())
  #expect(firstSession.bestExerciseNames.isEmpty)
}

@Test func builtInPlanMatchesEveryPrescriptionInTheUsersUpdatedPDF() throws {
  struct Row: Decodable {
    let name: String
    let sets: Int
    let low: Int
    let high: Int
    let perLeg: Bool
  }
  struct Step: Decodable {
    let step: Int
    let exercises: [Row]
  }
  let url = try testFixtureURL("plan-v3-from-pdf.json")
  let expected = try JSONDecoder().decode([Step].self, from: Data(contentsOf: url))
  let plan = Program.builtIn
  #expect(plan.steps.count == expected.count)
  #expect(plan.closedDays == [7])
  for step in expected {
    let session = plan.steps[step.step - 1]
    #expect(session.exercises.count == step.exercises.count)
    for (lift, row) in zip(session.exercises, step.exercises) {
      #expect(lift.name == row.name)
      #expect(lift.sets == row.sets && lift.low == row.low && lift.high == row.high)
      #expect(lift.perLeg == row.perLeg)
    }
  }
}

@Test func noteActionsCannotTargetANewActiveSessionAndRetainAtomicValidation() throws {
  let date = try #require(DayKey.date(from: "2026-11-23"))
  var log = TrainingLog()
  log.advance(on: date)
  let lift = try #require(log.active?.session.exercises.first)
  let action = CoachAction(kind: .setExerciseNote, exercise: lift.id, note: "Setup cue")
  var message = CoachMessage(role: .assistant, text: "Review notes")
  message.captureActionContext(in: log, day: DayKey.string(from: date))
  log.discard()
  log.advance(on: date)
  #expect(throws: FileFormatError.self) {
    try message.validateActionContext([action], in: log, now: date)
  }
  #expect(throws: FileFormatError.self) {
    try CoachAction(kind: .setWorkoutNote, note: String(repeating: "x", count: 4001)).applying(
      to: log)
  }
  #expect(throws: FileFormatError.self) {
    try CoachAction(
      kind: .setExerciseNote, exercise: lift.id, note: String(repeating: "x", count: 2001)
    ).applying(to: log)
  }
}

@Test func backupValidationRejectsCollidingRecordsAndInvalidSnapshotFields() throws {
  let date = try #require(DayKey.date(from: "2026-11-23"))
  var log = TrainingLog()
  log.advance(on: date)
  let active = try #require(log.active)
  #expect(log.isValid)
  var duplicate = log
  var completed = active
  completed.completed = date
  duplicate.history = [completed]
  #expect(!duplicate.isValid)
  var invalidNote = log
  invalidNote.active?.session.exercises[0].note = String(repeating: "x", count: 2001)
  #expect(!invalidNote.isValid)
  var orphan = log
  orphan.active?.sets[UUID().uuidString] = [.init(reps: 8, weight: 40)]
  #expect(!orphan.isValid)
  var duplicateSets = log
  let set = WorkingSet(reps: 8, weight: 40)
  duplicateSets.active?.sets[active.session.exercises[0].id] = [set, set]
  #expect(!duplicateSets.isValid)
  var duplicateMetrics = log
  let metric = BodyMetric(date: date, kind: .weight, value: 70)
  duplicateMetrics.metrics = [metric, metric]
  #expect(!duplicateMetrics.isValid)
}
