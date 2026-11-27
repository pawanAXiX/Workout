import Foundation

extension CoachAction {
  func applyingWorkspaceTool(to original: TrainingLog, now: Date, calendar: Calendar) throws -> (
    TrainingLog, String
  )? {
    var log = original
    switch kind {
    case .removeSessionExercise:
      guard exercise != nil else {
        throw FileFormatError.message("Choose the exercise to remove from this session.")
      }
      let lift = try activeSetExercise(in: log)
      try log.removeSessionExercise(lift.id, now: now)
      return (log, "Removed \(lift.name) from this session. The program is unchanged.")
    case .deleteProgram, .setProgramLock:
      let target = try log.program(matching: name ?? program)
      if kind == .deleteProgram {
        try log.deleteProgram(target.id, now: now)
        return (log, "Deleted \(target.name). Completed history is kept.")
      }
      guard let enabled else { throw FileFormatError.message("Choose whether deletion is locked.") }
      try log.setProgramLock(target.id, locked: enabled, now: now)
      return (
        log,
        enabled ? "Locked deletion for \(target.name)." : "Unlocked deletion for \(target.name)."
      )
    case .setNutritionDefaults:
      guard !(deriveCalories == true && kcal != nil) else {
        throw FileFormatError.message(
          "Choose either reported calories or calories derived from macros.")
      }
      var values = log.settings?.nutritionDefaults ?? NutritionDefaults(on: now, calendar: calendar)
      if let enabled { values.enabled = enabled }
      if let nutritionMode {
        values.mode = nutritionMode
      } else if proteinG != nil || carbsG != nil || fatG != nil {
        values.mode = .macros
      }
      if let kcal { values.kcal = kcal }
      if let proteinG { values.proteinG = proteinG }
      if let carbsG { values.carbsG = carbsG }
      if let fatG { values.fatG = fatG }
      if deriveCalories == true {
        guard values.mode == .macros else {
          throw FileFormatError.message("Choose a macro breakdown before deriving calories.")
        }
        values.kcal = nil
      }
      try log.setNutritionDefaults(values, now: now, calendar: calendar)
      return (
        log,
        values.enabled
          ? "Saved daily defaults for completed days without nutrition entries."
          : "Disabled daily nutrition defaults."
      )
    default: return nil
    }
  }
}

package enum CoachProgramWorkspaces {
  package static func read(_ log: TrainingLog) throws -> String {
    let privacy = log.coachPrivacy ?? CoachPrivacy()
    guard privacy.program else {
      throw FileFormatError.message("Program sharing is off in Coach settings.")
    }
    let values: [ContextValue] = log.programs.filter { !$0.record.isDeleted }.map { program in
      var value: [String: ContextValue] = [
        "programID": .string(program.id.uuidString), "name": .string(program.name),
        "active": .bool(program.id == log.selectedProgramID),
        "deletionLocked": .bool(program.deletionLocked),
      ]
      if privacy.workouts, let draft = log.unfinishedWorkout(for: program.id) {
        value["unfinishedWorkoutID"] = .string(draft.id.uuidString)
        value["workout"] = .string(draft.session.name)
        value["loggedSets"] = .number(Double(draft.setCount))
      }
      return .object(value)
    }
    return String(
      decoding: try JSONEncoder().encode(["programs": ContextValue.array(values)]), as: UTF8.self)
  }
}
