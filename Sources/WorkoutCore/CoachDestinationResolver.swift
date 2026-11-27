import Foundation

extension CoachAction {
    package func matchingHistory(in log: TrainingLog, calendar: Calendar = .current) throws -> [WorkoutEntry] {
        if let day, DayKey.date(from: day, calendar: calendar) == nil {
            throw FileFormatError.message("Choose a valid date for workout history.")
        }
        let programID = try program.map { try log.program(matching: $0).id }
        let workoutName = step ?? name
        return log.visibleHistory.filter { entry in
            (entryID.map { entry.id == $0 } ?? true)
                && (day.map { DayKey.string(from: entry.started, calendar: calendar) == $0 } ?? true)
                && (programID.map { entry.programID == $0 } ?? true)
                && (workoutName.map { entry.session.name.caseInsensitiveCompare($0) == .orderedSame } ?? true)
        }.sorted { $0.started > $1.started }
    }

    package func historyDetail(in log: TrainingLog, calendar: Calendar = .current) throws -> WorkoutEntry {
        let matches = try matchingHistory(in: log, calendar: calendar)
        guard let entry = matches.first else { throw FileFormatError.message("There’s no logged workout for that selection.") }
        if entryID == nil, day != nil, matches.count > 1 {
            throw FileFormatError.message("More than one workout matches that day. Open History for that date to choose one.")
        }
        return entry
    }

    package func plannedWorkout(in log: TrainingLog, today: Date = .now, calendar: Calendar = .current) throws -> TrainingSession {
        let program = try selectedProgram(in: log)
        if step != nil || name != nil || position != nil {
            var selection = self
            selection.step = step ?? name
            if let index = try selection.scheduleStep(in: program) { return program.steps[index] }
        }
        guard let day else {
            let index = program.id == log.program.id ? log.resolvedStep(on: today, calendar: calendar) : 0
            return program.steps[index]
        }
        guard let date = DayKey.date(from: day, calendar: calendar), date >= calendar.startOfDay(for: today) else {
            throw FileFormatError.message("Choose a planned date from today onward.")
        }
        let source = program.id == log.program.id ? log : TrainingLog(program: program)
        let currentProjection = source.projection(today: today, calendar: calendar)
        let projected = currentProjection.first { calendar.isDate($0.date, inSameDayAs: date) }
            ?? source.projectionPreview(start: date, today: today, calendar: calendar).first
        switch projected?.kind {
        case .step(let index): return program.steps[index]
        case .closed: throw FileFormatError.message("The gym is closed that day. Open the projection to choose another date.")
        case .extraRest: throw FileFormatError.message("That day is marked as extra rest.")
        case nil: throw FileFormatError.message("That date has no planned workout.")
        }
    }
}
