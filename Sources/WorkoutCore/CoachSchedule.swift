import Foundation

extension CoachAction {
    package func scheduleStep(in program: Program) throws -> Int? {
        let named = try step.map { _ in try selectedStep(in: program) }
        if let position {
            guard position > 0, program.steps.indices.contains(position - 1), named == nil || named == position - 1 else {
                throw FileFormatError.message("Choose a cycle step number that matches the selected workout.")
            }
            return position - 1
        }
        return named
    }
}

enum CoachSchedule {
    static func read(_ action: CoachAction, log: TrainingLog, now: Date = .now,
                     calendar: Calendar = .current) throws -> String {
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        guard privacy.program else {
            throw FileFormatError.message("Program sharing is off in Coach settings.")
        }
        let start: Date?
        if let day = action.day {
            guard let date = DayKey.date(from: day, calendar: calendar),
                  date >= calendar.startOfDay(for: now) else {
                throw FileFormatError.message("Choose a valid starting date from today onward.")
            }
            start = date
        } else { start = nil }
        let days = log.projectionPreview(start: start, fromFirst: action.fromFirst, today: now, calendar: calendar)
        let result: [String: ContextValue] = [
            "program": .string(log.program.name),
            "fromFirst": .bool(action.fromFirst ?? log.settings?.fromFirst ?? false),
            "days": .array(days.map { date in
                var row: [String: ContextValue] = [
                    "day": .string(DayKey.string(from: date.date, calendar: calendar)),
                    "overridden": .bool(date.isOverridden)
                ]
                if privacy.workouts {
                    let canChange = log.canChangeWorkout(on: date.date, today: now, calendar: calendar)
                    row["canChange"] = .bool(canChange)
                    if !canChange,
                       let reason = log.scheduleChangeIssue(on: date.date, today: now, calendar: calendar) {
                        row["changeBlockedReason"] = .string(reason)
                    }
                }
                switch date.kind {
                case .closed: row["kind"] = .string("closed")
                case .extraRest: row["kind"] = .string("extraRest")
                case .step(let index):
                    let step = log.program.steps[index]
                    row["kind"] = .string(step.isRest ? "rest" : "workout")
                    row["step"] = .string(step.name)
                    row["stepID"] = .string(step.id.uuidString)
                    row["position"] = .number(Double(index + 1))
                }
                return .object(row)
            })
        ]
        return String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
    }
}
