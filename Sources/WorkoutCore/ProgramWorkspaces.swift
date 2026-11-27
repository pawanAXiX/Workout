import Foundation

extension Program {
  package var deletionLocked: Bool { isLocked ?? isBuiltIn }
}

extension TrainingLog {
  package var unfinishedWorkouts: [WorkoutEntry] {
    (active.map { [$0] } ?? []) + (suspendedWorkouts ?? [])
  }

  package func unfinishedWorkout(for programID: UUID) -> WorkoutEntry? {
    unfinishedWorkouts.first { $0.programID == programID }
  }

  package mutating func setProgramLock(_ id: UUID, locked: Bool, now: Date = .now) throws {
    guard let index = programs.firstIndex(where: { $0.id == id && !$0.record.isDeleted }) else {
      throw FileFormatError.message("Choose an existing program.")
    }
    programs[index].isLocked = locked
    programs[index].record.touch(now)
  }

  package mutating func deleteProgram(_ id: UUID, now: Date = .now) throws {
    guard id != selectedProgramID else {
      throw FileFormatError.message("Switch to another program before deleting the active program.")
    }
    guard let index = programs.firstIndex(where: { $0.id == id && !$0.record.isDeleted }) else {
      throw FileFormatError.message("Choose an existing program.")
    }
    guard !programs[index].deletionLocked else {
      throw FileFormatError.message("Unlock this program before deleting it.")
    }
    programs[index].record.isDeleted = true
    programs[index].record.touch(now)
    suspendedWorkouts?.removeAll { $0.programID == id }
    if suspendedWorkouts?.isEmpty == true { suspendedWorkouts = nil }
    if var progress = states[id] {
      progress.savedDayOverrides = nil
      progress.suspendedRestDeadline = nil
      progress.record.touch(now)
      states[id] = progress
    }
  }

  /// Removes this occurrence and its sets only from the running session snapshot.
  package mutating func removeSessionExercise(_ placementID: String, now: Date = .now) throws {
    guard var entry = active,
      let index = entry.session.exercises.firstIndex(where: { $0.id == placementID })
    else {
      throw FileFormatError.message("Choose an exercise in the active workout.")
    }
    let oldGroup = entry.session.exercises[index].supersetID
    entry.session.exercises.remove(at: index)
    if let oldGroup {
      for index in entry.session.exercises.indices where entry.session.exercises[index].supersetID == oldGroup {
        entry.session.exercises[index].supersetID = nil
        entry.session.exercises[index].record.touch(now)
      }
    }
    entry.sets.removeValue(forKey: placementID)
    entry.record.touch(now)
    active = entry
    restDeadline = nil
  }
}
