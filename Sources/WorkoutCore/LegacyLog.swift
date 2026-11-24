import Foundation

private struct LegacyLog: Decodable {
    var history: [Entry]
    var active: Entry?
    var restDeadline: Date?

    struct Entry: Decodable {
        var id: UUID
        var step: Int
        var started: Date
        var sets: [String: [SetEntry]]
    }

    struct SetEntry: Decodable {
        var reps: Int
        var weight: Double?
    }
}

extension TrainingLog {
    package static func migrate(_ data: Data, calendar: Calendar = .current) throws -> TrainingLog {
        let legacy = try JSONDecoder().decode(LegacyLog.self, from: data)
        var log = TrainingLog()
        let program = log.program
        var state = log.state

        func convert(_ entry: LegacyLog.Entry, cycle: Int) -> WorkoutEntry? {
            guard program.steps.indices.contains(entry.step) else { return nil }
            let session = TrainingPlan.previousSessions[entry.step]
            var result = WorkoutEntry(programID: program.id, step: entry.step, cycle: cycle,
                                      started: entry.started, session: session)
            result.record = Record(id: entry.id)
            for exercise in session.exercises {
                result.sets[exercise.id] = entry.sets[exercise.name]?.map {
                    WorkingSet(reps: $0.reps, weight: $0.weight)
                }.filter(\.isValid)
            }
            return result
        }

        for item in legacy.history {
            guard var entry = convert(item, cycle: state.cycleCount) else { continue }
            entry.completed = entry.started
            log.history.append(entry)
            state.pointer = (entry.step + 1) % program.steps.count
            if state.pointer == 0 { state.cycleCount += 1 }
            if !entry.session.isRest {
                state.lastCompletedDate = entry.started
                if state.firstTrainingDate == nil { state.firstTrainingDate = entry.started }
            }
            state.restReadyOn = program.steps[state.pointer].isRest
                ? calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: entry.started)) : nil
        }
        if let draft = legacy.active.flatMap({ convert($0, cycle: state.cycleCount) }), !draft.session.isRest {
            log.active = draft
            state.pointer = draft.step
            state.restReadyOn = nil
            log.restDeadline = legacy.restDeadline
        }
        log.states[program.id] = state
        return log
    }
}
