import Foundation
import Testing

@testable import WorkoutCore

@Test func profileMeasurementsReuseHistoryAndRespectBodySharing() throws {
  var log = TrainingLog()
  let date = try #require(DayKey.date(from: "2026-11-26"))
  let command = try #require(
    CoachDirectCommand.workflow(
      "Save weight 73 kg, height 178 cm, waist 84 cm, body fat 20%", today: date))
  log = try command.applying(to: log, now: date).0
  #expect(log.metrics.count == 4)
  let id = try #require(log.latestMeasurement(.height)?.id)
  let updated = log.saveMeasurements([.height: 179], on: date)
  #expect(updated)
  #expect(log.latestMeasurement(.height)?.id == id)
  #expect(log.metrics.count == 4)
  let older = try #require(DayKey.date(from: "2026-11-25"))
  let backdated = log.saveMeasurements([.height: 177], on: older)
  #expect(backdated)
  #expect(log.latestMeasurement(.height)?.value == 179)
  let before = try WorkoutFiles.json(log)
  let invalid = log.saveMeasurements([.height: 301, .weight: 80], on: date)
  #expect(!invalid)
  #expect(try WorkoutFiles.json(log) == before)
  let restored = try JSONDecoder().decode(TrainingLog.self, from: before)
  #expect(restored.latestMeasurement(.height)?.id == id)
  #expect(restored.latestMeasurement(.weight)?.value == 73)
  let context = try CoachContextBuilder.build(restored, today: date)
  #expect(context.contains("profileMeasurements") && context.contains("heightCm"))
  var privacy = CoachPrivacy()
  privacy.body = false
  log.coachPrivacy = privacy
  let privateContext = try CoachContextBuilder.build(log, today: date)
  #expect(
    !privateContext.contains("profileMeasurements") && !privateContext.contains("bodyMetrics"))
  #expect(!privateContext.contains("heightCm"))
  #expect(
    !(try CoachContextBuilder.build(restored, today: date, programOnly: true)).contains(
      "profileMeasurements"))
  #expect(CoachDirectCommand.workflow("Save height 178 cm, height 179 cm", today: date) == nil)
  let tool = try #require(LocalCoachTools.decode(["kind": "saveMeasurements", "heightCm": 180]))
  let updatedLog = try tool.applying(to: restored, now: date).0
  #expect(updatedLog.latestMeasurement(.height)?.value == 180)
  let query = CoachAction(kind: .getMeasurementData, day: "2026-11-26", metric: "Height")
  let data = try Data(LocalCoachTools.read(query, from: updatedLog).utf8)
  let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
  #expect(result["matchingMeasurements"] as? Int == 1)
  let deleted = try CoachAction(kind: .deleteMeasurement, day: "2026-11-26", metric: "Height")
    .applying(to: updatedLog, now: date).0
  #expect(deleted.latestMeasurement(.height)?.value == 177)
  #expect(deleted.latestMeasurement(.weight)?.value == 73)
}

@Test func profileNavigationUsesClearScopeDestinations() {
  #expect(CoachNavigation.command("Open my profile")?.screen == .profile)
  #expect(CoachNavigation.command("Open connected accounts")?.screen == .connections)
  #expect(CoachNavigation.command("Open data & files")?.screen == .dataFiles)
  #expect(CoachNavigation.command("Open settings")?.screen == .settings)
  // Old conversations remain decodable and route to the existing program editor.
  #expect(CoachNavigation.command("Open recommended reps")?.screen == .recommendedReps)
}

@Test func recommendedRepsAreIndependentAcrossProgramsAndWorkoutPlacements() throws {
  var log = TrainingLog()
  try log.reconcileExerciseCatalog()
  let first = log.program
  let original = first.steps[0].exercises[0]
  var second = first.copy(named: "Second program")
  // The same library exercise appears in another workout in the second program.
  var additional = second.steps[0]
  additional.record = Record()
  additional.templateRecord = Record()
  additional.name = "Another workout"
  for index in additional.exercises.indices { additional.exercises[index].record = Record() }
  second.steps.append(additional)
  log.saveProgram(second)
  let target = second.steps[0].exercises[0]
  #expect(target.exerciseID == original.exerciseID)
  try log.setRecommendedReps(
    17, exerciseID: target.id, programID: second.id, stepID: second.steps[0].id)
  let saved = try #require(log.programs.first { $0.id == second.id })
  #expect(saved.steps[0].exercises[0].repRecommendation == 17)
  #expect(saved.steps.last?.exercises[0].repRecommendation == original.repRecommendation)
  #expect(log.program.steps[0].exercises[0].repRecommendation == original.repRecommendation)
  log.switchProgram(to: second.id)
  #expect(log.program.steps[0].exercises[0].repRecommendation == 17)
  log.switchProgram(to: first.id)
  #expect(log.program.steps[0].exercises[0].repRecommendation == original.repRecommendation)
  let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
  #expect(
    restored.programs.first { $0.id == second.id }?.steps[0].exercises[0].repRecommendation == 17)
}
