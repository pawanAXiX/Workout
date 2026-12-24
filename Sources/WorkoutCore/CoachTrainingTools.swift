import Foundation

extension CoachAction {
  package static func workoutNote(_ note: String, entryID: UUID? = nil) -> CoachAction {
    CoachAction(kind: .setWorkoutNote, entryID: entryID, note: note)
  }
  package static func exerciseNote(_ note: String, exercise: String, permanent: Bool) -> CoachAction
  {
    CoachAction(kind: .setExerciseNote, exercise: exercise, permanent: permanent, note: note)
  }
  package static func automaticRest(_ enabled: Bool, exercise: String, permanent: Bool)
    -> CoachAction
  {
    CoachAction(kind: .setAutomaticRest, exercise: exercise, permanent: permanent, enabled: enabled)
  }
  func applyingTrainingTool(to original: TrainingLog, now: Date) throws -> (TrainingLog, String)? {
    var log = original
    switch kind {
    case .setWorkoutNote:
      guard let note, note.count <= 4000 else {
        throw FileFormatError.message("Keep workout notes within 4,000 characters.")
      }
      let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
      if let entryID {
        guard
          let index = log.history.firstIndex(where: { $0.id == entryID && !$0.record.isDeleted })
        else {
          throw FileFormatError.message("Choose a saved workout.")
        }
        log.history[index].note = text.isEmpty ? nil : text
        log.history[index].record.touch(now)
      } else {
        guard var active = log.active else {
          throw FileFormatError.message("Start a workout or choose a saved workout.")
        }
        active.note = text.isEmpty ? nil : text
        active.record.touch(now)
        log.active = active
      }
      return (log, text.isEmpty ? "Cleared workout notes." : "Saved workout notes.")
    case .setExerciseNote, .setAutomaticRest:
      guard exercise != nil else { throw FileFormatError.message("Choose an exercise.") }
      if kind == .setExerciseNote, note == nil || (note?.count ?? 0) > 2000 {
        throw FileFormatError.message("Keep exercise notes within 2,000 characters.")
      }
      if kind == .setAutomaticRest, enabled == nil {
        throw FileFormatError.message("Choose whether the rest timer is enabled.")
      }
      func edit(_ lift: inout Exercise) {
        if kind == .setExerciseNote {
          let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
          lift.note = text.isEmpty ? nil : text
        } else {
          lift.automaticRest = enabled
        }
        lift.record.touch(now)
      }
      if program == nil, step == nil, var active = log.active {
        let index = try selectedLift(in: active.session)
        let placementID = active.session.exercises[index].id
        edit(&active.session.exercises[index])
        active.record.touch(now)
        log.active = active
        if permanent == true {
          guard let planIndex = log.programs.firstIndex(where: { $0.id == active.programID }),
            let stepIndex = log.programs[planIndex].steps.firstIndex(where: {
              $0.id == active.session.id
            }),
            let liftIndex = log.programs[planIndex].steps[stepIndex].exercises.firstIndex(where: {
              $0.id == placementID && $0.exerciseID == active.session.exercises[index].exerciseID
            })
          else {
            throw FileFormatError.message(
              "This exercise has no matching entry in the current plan. Save the change for this session only."
            )
          }
          var plan = log.programs[planIndex]
          edit(&plan.steps[stepIndex].exercises[liftIndex])
          log.saveProgram(plan, on: now)
        }
      } else {
        var plan = try selectedProgram(in: log)
        let stepIndex: Int
        if step != nil {
          stepIndex = try selectedStep(in: plan)
        } else {
          let matches = plan.steps.indices.filter { (try? selectedLift(in: plan.steps[$0])) != nil }
          guard matches.count == 1, let match = matches.first else {
            throw FileFormatError.message("Choose a workout step for this exercise.")
          }
          stepIndex = match
        }
        let index = try selectedLift(in: plan.steps[stepIndex])
        edit(&plan.steps[stepIndex].exercises[index])
        log.saveProgram(plan, on: now)
      }
      return (
        log,
        kind == .setExerciseNote
          ? "Saved exercise notes."
          : (enabled == true
            ? "Enabled automatic rest for this exercise."
            : "Disabled automatic rest for this exercise.")
      )
    case .setPlatePreferences:
      var settings = log.settings ?? ProjectionSettings()
      var values = settings.platePreferences ?? PlatePreferences()
      if let barKg { values.barKg = barKg }
      if let platesKg { values.platesKg = platesKg }
      guard values.isValid else {
        throw FileFormatError.message(
          "Use a bar from 0–100 kg and unique plate sizes from 0.05–100 kg.")
      }
      settings.platePreferences = values
      log.settings = settings
      return (log, "Saved plate calculator preferences.")
    case .setTrainingPreferences:
      var settings = log.settings ?? ProjectionSettings()
      var values = settings.trainingPreferences ?? TrainingPreferences()
      if let trainingGoal { values.goal = trainingGoal }
      if let experience { values.experience = experience }
      if let equipment { values.equipment = equipment }
      if let durationMinutes { values.durationMinutes = durationMinutes }
      guard values.isValid else {
        throw FileFormatError.message("Choose equipment and a session length from 15–180 minutes.")
      }
      settings.trainingPreferences = values
      log.settings = settings
      return (log, "Saved training preferences for Coach. Your workout program is unchanged.")
    default: return nil
    }
  }
}

package enum CoachTrainingTools {
  package static func read(_ action: CoachAction, log: TrainingLog) throws -> String {
    if action.kind == .getPlatePlan {
      guard let weight = action.weightKg else {
        throw FileFormatError.message("Enter the total barbell weight in kilograms.")
      }
      var preferences = log.settings?.platePreferences ?? PlatePreferences()
      if let bar = action.barKg { preferences.barKg = bar }
      if let plates = action.platesKg { preferences.platesKg = plates }
      let value = try PlateCalculator.calculate(totalKg: weight, preferences: preferences)
      let response: [String: ContextValue] = [
        "requestedKg": .number(weight), "loadedKg": .number(value.loadedKg),
        "barKg": .number(preferences.barKg),
        "availablePlateSizesKg": .array(preferences.platesKg.map(ContextValue.number)),
        "platesPerSideKg": .array(value.perSide.map(ContextValue.number)),
        "shortfallKg": .number(value.differenceKg), "exact": .bool(value.isExact),
        "note": .string(
          "Load the same plates on each side. This assumes enough pairs of each available size."),
      ]
      return String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
    }
    guard action.kind == .getWorkoutRecap else {
      throw FileFormatError.message("Choose a training lookup tool.")
    }
    guard (log.coachPrivacy ?? CoachPrivacy()).workouts else {
      throw FileFormatError.message("Workout sharing is off in Coach settings.")
    }
    let entry =
      action.entryID.flatMap { id in log.visibleHistory.first { $0.id == id } }
      ?? (action.entryID == nil ? log.active ?? log.visibleHistory.last : nil)
    guard let entry else { throw FileFormatError.message("Choose a saved or active workout.") }
    let recap = WorkoutRecap(entry: entry, log: log)
    let response: [String: ContextValue] = [
      "workoutID": .string(entry.id.uuidString), "workout": .string(entry.session.name),
      "workingSets": .number(Double(recap.sets)), "volumeKg": .number(recap.volumeKg),
      "durationMinutes": .number(Double(recap.durationMinutes)),
      "newEstimatedMaxBests": .array(recap.bestExerciseNames.map(ContextValue.string)),
      "note": entry.note.map(ContextValue.string) ?? .null,
    ]
    return String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
  }
}
