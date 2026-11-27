import Foundation

package struct NutritionDefaults: Codable, Sendable {
  package var enabled = false
  package var mode: NutritionMode = .calories
  package var kcal: Double?
  package var proteinG: Double = 0
  package var carbsG: Double = 0
  package var fatG: Double = 0
  package var startDayKey: String
  package var lastProcessedDayKey: String?

  package init(on date: Date = .now, calendar: Calendar = .current) {
    startDayKey = DayKey.string(from: date, calendar: calendar)
  }
  package var isValid: Bool {
    guard DayKey.date(from: startDayKey) != nil,
      lastProcessedDayKey.map({ DayKey.date(from: $0) != nil }) ?? true
    else { return false }
    if !enabled { return true }
    guard let date = DayKey.date(from: startDayKey) else { return false }
    return entry(on: date).isValid
  }
  func entry(on date: Date, calendar: Calendar = .current) -> NutritionEntry {
    let key = DayKey.string(from: date, calendar: calendar)
    var value = NutritionEntry(
      id: Exercise.catalogID(for: "nutrition-default-" + key), date: date,
      label: "Daily nutrition default", mode: mode, directKcal: kcal, protein: proteinG,
      carbs: carbsG, fat: fatG, calendar: calendar)
    value.isAutomaticDefault = true
    return value
  }
}

extension TrainingLog {
  /// Backfill completed empty days from activation onward. A processing cursor
  /// prevents deleted entries being recreated. Real entries always take priority.
  @discardableResult
  package mutating func applyNutritionDefaults(on now: Date, calendar: Calendar = .current) -> Bool
  {
    guard var settings, var defaults = settings.nutritionDefaults, defaults.enabled,
      defaults.isValid,
      let start = DayKey.date(from: defaults.startDayKey, calendar: calendar),
      let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))
    else { return false }
    let next =
      defaults.lastProcessedDayKey.flatMap { DayKey.date(from: $0, calendar: calendar) }
      .flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } ?? start
    var date = max(start, next)
    guard date <= yesterday else { return false }
    var entries = nutritionEntries ?? []
    var occupied = Set(entries.map(\.dayKey))
    while date <= yesterday {
      let key = DayKey.string(from: date, calendar: calendar)
      if !occupied.contains(key) {
        entries.append(defaults.entry(on: date, calendar: calendar))
        occupied.insert(key)
      }
      defaults.lastProcessedDayKey = key
      guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: date), tomorrow > date else {
        break
      }
      date = tomorrow
    }
    nutritionEntries = entries.isEmpty ? nil : entries
    settings.nutritionDefaults = defaults
    self.settings = settings
    record.touch(now)
    return true
  }

  package mutating func setNutritionDefaults(
    _ candidate: NutritionDefaults, now: Date = .now, calendar: Calendar = .current
  ) throws {
    guard candidate.isValid else {
      throw FileFormatError.message("Enter valid calories or macros for the daily fallback.")
    }
    // Finish old days with the old settings before a future-only change.
    applyNutritionDefaults(on: now, calendar: calendar)
    var values = candidate
    values.startDayKey = DayKey.string(from: now, calendar: calendar)
    values.lastProcessedDayKey = calendar.date(
      byAdding: .day, value: -1, to: calendar.startOfDay(for: now)
    )
    .map { DayKey.string(from: $0, calendar: calendar) }
    var preferences = settings ?? ProjectionSettings()
    preferences.nutritionDefaults = values
    settings = preferences
  }
}
