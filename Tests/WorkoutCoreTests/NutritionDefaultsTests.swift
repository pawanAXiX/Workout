import Foundation
import Testing

@testable import WorkoutCore

private func nutritionDate(_ day: Int) throws -> Date {
  try #require(DayKey.date(from: "2026-11-\(day)"))
}

@Test func nutritionDefaultsBackfillOnlyCompletedEmptyDaysAndAreIdempotent() throws {
  let first = try nutritionDate(20)
  let now = try nutritionDate(24)
  var log = TrainingLog()
  var defaults = NutritionDefaults(on: first)
  defaults.enabled = true
  defaults.mode = .macros
  defaults.proteinG = 100
  defaults.carbsG = 200
  defaults.fatG = 50
  try log.setNutritionDefaults(defaults, now: first)
  let manual = NutritionEntry(
    date: try nutritionDate(21), label: "Lunch only", mode: .calories, directKcal: 500)
  log.saveNutrition(manual)
  let changed = log.applyNutritionDefaults(on: now)
  #expect(changed)
  #expect(log.nutritionEntries?.count == 4)
  #expect(log.nutrition(on: try nutritionDate(20)).kcal == 1650)
  #expect(log.nutrition(on: try nutritionDate(21)).kcal == 500)
  #expect(log.nutrition(on: now).kcal == 0)
  #expect(log.nutrition(on: try nutritionDate(20)).includesDefaults)
  let originalIDs = Set(log.nutritionEntries!.map(\.id))
  let repeated = log.applyNutritionDefaults(on: now)
  #expect(!repeated && Set(log.nutritionEntries!.map(\.id)) == originalIDs)
  #expect(log.isValid)
  #expect(String(decoding: WorkoutFiles.nutritionCSV(log), as: UTF8.self).contains("daily_default"))
}

@Test func realEntriesReplaceFallbackAndDeletingFallbackDoesNotRecreateIt() throws {
  let first = try nutritionDate(20)
  let now = try nutritionDate(22)
  var log = TrainingLog()
  var defaults = NutritionDefaults(on: first)
  defaults.enabled = true
  defaults.kcal = 2000
  try log.setNutritionDefaults(defaults, now: first)
  log.applyNutritionDefaults(on: now)
  let fallback = try #require(log.nutritionEntries?.first { $0.dayKey == "2026-11-20" })
  log.saveNutrition(.init(date: first, label: "Actual", mode: .calories, directKcal: 1700))
  #expect(log.nutrition(on: first).kcal == 1700)
  #expect(log.nutritionEntries?.contains { $0.id == fallback.id } == false)
  let other = try #require(log.nutritionEntries?.first { $0.dayKey == "2026-11-21" })
  log.deleteNutrition(other.id)
  log.applyNutritionDefaults(on: now)
  #expect(log.nutrition(on: try nutritionDate(21)).kcal == 0)
}

@Test func defaultChangesSettleOldDaysAndApplyNewValuesOnlyGoingForward() throws {
  let first = try nutritionDate(20)
  let middle = try nutritionDate(22)
  let end = try nutritionDate(24)
  var log = TrainingLog()
  var defaults = NutritionDefaults(on: first)
  defaults.enabled = true
  defaults.kcal = 2000
  try log.setNutritionDefaults(defaults, now: first)
  defaults.kcal = 1800
  try log.setNutritionDefaults(defaults, now: middle)
  log.applyNutritionDefaults(on: end)
  #expect(log.nutrition(on: try nutritionDate(20)).kcal == 2000)
  #expect(log.nutrition(on: try nutritionDate(21)).kcal == 2000)
  #expect(log.nutrition(on: try nutritionDate(22)).kcal == 1800)
  let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
  #expect(restored.nutritionEntries?.count == 4 && restored.isValid)
  defaults.enabled = false
  try log.setNutritionDefaults(defaults, now: end)
  let disabled = log.applyNutritionDefaults(on: try nutritionDate(26))
  #expect(!disabled && log.nutritionEntries?.count == 4)
}

@Test func nutritionDefaultToolsRespectPrivacyAndDoNotMarkFallbacksAsActualIntake() throws {
  let first = try nutritionDate(20)
  let now = try nutritionDate(22)
  let action = CoachAction(kind: .setNutritionDefaults, kcal: 2100, enabled: true)
  var log = try action.applying(to: TrainingLog(), now: first).0
  log.applyNutritionDefaults(on: now)
  #expect(
    LocalCoachTools.decode(["kind": "setNutritionDefaults", "enabled": true, "kcal": 2100]) != nil)
  let response = try LocalCoachTools.read(
    CoachAction(kind: .getNutritionData, day: "2026-11-20"), from: log)
  #expect(response.contains("dailyDefault") && response.contains("includesDefaultFilledValues"))
  #expect(try CoachContextBuilder.build(log, today: now).contains("not observed intake"))
  var privacy = CoachPrivacy()
  privacy.nutrition = false
  log.coachPrivacy = privacy
  #expect(!(try CoachContextBuilder.build(log, today: now)).contains("nutritionDefaultPolicy"))
  var invalid = NutritionDefaults(on: first)
  invalid.enabled = true
  invalid.kcal = -1
  #expect(throws: FileFormatError.self) { try log.setNutritionDefaults(invalid, now: first) }
}

@Test func nutritionRollingAveragesKeepTheFallbackProvenance() throws {
  let first = try nutritionDate(20)
  let next = try nutritionDate(21)
  var log = TrainingLog()
  var defaults = NutritionDefaults(on: first)
  defaults.enabled = true
  defaults.kcal = 1800
  try log.setNutritionDefaults(defaults, now: first)
  log.applyNutritionDefaults(on: next)
  log.saveNutrition(.init(date: next, label: "Actual", mode: .calories, directKcal: 1700))
  let trend = InsightsCalculator.nutritionTrend(log.nutritionEntries ?? [], endingOn: next)
  let point = try #require(trend.last)
  #expect(!point.totals.includesDefaults && point.averageIncludesDefaults)
  #expect(throws: FileFormatError.self) {
    try CoachAction(kind: .setNutritionDefaults, kcal: 2000, deriveCalories: true).applying(
      to: log, now: next)
  }
}
