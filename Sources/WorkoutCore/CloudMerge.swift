import Foundation

extension TrainingLog {
    package func mergingCloud(_ remote: TrainingLog) -> TrainingLog {
        var result = self
        result.programs = merged(programs, remote.programs, by: \.record)
        result.history = merged(history, remote.history, by: \.record).sorted { $0.started < $1.started }
        result.metrics = merged(metrics, remote.metrics, by: \.record).sorted { $0.date < $1.date }
        if exerciseDefinitions != nil || remote.exerciseDefinitions != nil {
            result.exerciseDefinitions = merged(exerciseDefinitions ?? [], remote.exerciseDefinitions ?? [], by: \.record)
        }

        for program in result.programs {
            let ours = states[program.id]
            let theirs = remote.states[program.id]
            let fromRemote = theirs.map { $0.record.updatedAt > (ours?.record.updatedAt ?? .distantPast) } ?? false
            var state = (fromRemote ? theirs : ours) ?? ProgramState()
            let owner = (fromRemote ? remote.programs : programs).first { $0.id == program.id }
            let original = owner.flatMap { $0.steps.indices.contains(state.pointer) ? $0.steps[state.pointer].id : nil }
            state.pointer = program.steps.firstIndex { $0.id == original } ?? min(state.pointer, program.steps.count - 1)
            if original != program.steps[state.pointer].id { state.restReadyOn = nil }
            state.suspendedRestDeadline = ours?.suspendedRestDeadline
            state.savedDayOverrides = ours?.savedDayOverrides
            result.states[program.id] = state
        }
        if let draft = result.active, result.history.contains(where: { $0.id == draft.id }) { result.discard() }
        let completedIDs = Set(result.history.map(\.id))
        let deletedPrograms = Set(result.programs.filter { $0.record.isDeleted }.map(\.id))
        result.suspendedWorkouts?.removeAll { completedIDs.contains($0.id) || deletedPrograms.contains($0.programID) }
        return result
    }
}

private func merged<Value>(_ local: [Value], _ cloud: [Value], by field: KeyPath<Value, Record>) -> [Value] {
    var positions = Dictionary(uniqueKeysWithValues: local.enumerated().map { ($0.element[keyPath: field].id, $0.offset) })
    var result = local
    for value in cloud {
        let record = value[keyPath: field]
        if let index = positions[record.id] {
            if record.updatedAt > result[index][keyPath: field].updatedAt { result[index] = value }
        } else {
            positions[record.id] = result.count
            result.append(value)
        }
    }
    return result
}
