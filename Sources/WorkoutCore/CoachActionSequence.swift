import Foundation

package struct CoachActionSequence {
    package struct Step {
        package let index: Int
        package let action: CoachAction
    }

    package let writes: [Step]
    package let navigation: Step?

    package func applying(to log: TrainingLog, from message: CoachMessage, now: Date = .now,
                          calendar: Calendar = .current) throws -> (log: TrainingLog, results: [Int: String]) {
        try message.validateActionContext(writes.map(\.action), in: log, now: now, calendar: calendar)
        var draft = log
        var results: [Int: String] = [:]
        for (position, step) in writes.enumerated() {
            do {
                let outcome = try step.action.applying(to: draft, now: now, calendar: calendar)
                draft = outcome.0
                results[step.index] = outcome.1
            } catch {
                throw FileFormatError.message("Step \(position + 1): \(error.localizedDescription) No changes were saved.")
            }
        }
        return (draft, results)
    }
}

extension CoachMessage {
    package var pendingActionSequence: CoachActionSequence? {
        guard let controls, controls.completeActionSequence == true, let actions = controls.actions else { return nil }
        var pending = actions.enumerated().compactMap { index, action in
            action.kind.isReadOnly ? nil : CoachActionSequence.Step(index: index, action: action)
        }
        guard pending.count >= 2, pending.allSatisfy({ actionResults?[$0.index] == nil }) else { return nil }
        let navigation = pending.last?.action.kind == .openScreen ? pending.removeLast() : nil
        guard !pending.isEmpty, pending.allSatisfy({ $0.action.kind.appliesToLog }) else { return nil }
        return CoachActionSequence(writes: pending, navigation: navigation)
    }

    package mutating func captureActionContext(in log: TrainingLog, day: String) {
        let targets = Set((controls?.actions ?? []).compactMap(\.entryID))
        actionLibraryRevisions = Dictionary(uniqueKeysWithValues: (log.exerciseDefinitions ?? []).filter { targets.contains($0.id) }.map { ($0.id, $0.record.updatedAt) })
        actionHistoryRevisions = Dictionary(uniqueKeysWithValues: log.visibleHistory.filter { targets.contains($0.id) }.map { ($0.id, $0.record.updatedAt) })
        actionMetricRevisions = Dictionary(uniqueKeysWithValues: log.metrics.filter { targets.contains($0.id) && !$0.record.isDeleted }.map { ($0.id, $0.record.updatedAt) })
        actionNutrientCatalog = log.nutrients
        actionEquipmentState = log.equipmentActionState
        actionWorkoutID = log.active?.id
        actionWorkoutRevision = log.active?.record.updatedAt
        actionRestTimer = .init(deadline: log.restDeadline)
        actionProgramID = log.program.id
        actionDay = day
        let programs = log.programs.filter { !$0.record.isDeleted }
        actionProgramRevisions = Dictionary(programs.map { ($0.id, $0.record.updatedAt) }, uniquingKeysWith: { first, _ in first })
        actionProgramIDsByName = Self.unambiguousProgramNames(programs)
    }

    /// Advance the baseline only for changes caused by this reply's own execution.
    package mutating func advanceActionContext(from original: TrainingLog, to updated: TrainingLog) {
        for value in updated.exerciseDefinitions ?? [] where actionLibraryRevisions?[value.id] == original.exerciseDefinitions?.first(where: { $0.id == value.id })?.record.updatedAt {
            if actionLibraryRevisions?[value.id] != nil { actionLibraryRevisions?[value.id] = value.record.updatedAt }
        }
        if actionNutrientCatalog == original.nutrients { actionNutrientCatalog = updated.nutrients }
        for entry in updated.visibleHistory where actionHistoryRevisions?[entry.id] == original.history.first(where: { $0.id == entry.id })?.record.updatedAt {
            if actionHistoryRevisions?[entry.id] != nil { actionHistoryRevisions?[entry.id] = entry.record.updatedAt }
        }
        for metric in updated.metrics where actionMetricRevisions?[metric.id] == original.metrics.first(where: { $0.id == metric.id })?.record.updatedAt {
            if actionMetricRevisions?[metric.id] != nil { actionMetricRevisions?[metric.id] = metric.record.updatedAt }
        }
        if actionEquipmentState == original.equipmentActionState { actionEquipmentState = updated.equipmentActionState }
        if let actionRestTimer, actionRestTimer.deadline == original.restDeadline {
            self.actionRestTimer = .init(deadline: updated.restDeadline)
        }
        if actionWorkoutID == original.active?.id, actionWorkoutRevision == original.active?.record.updatedAt {
            actionWorkoutID = updated.active?.id
            actionWorkoutRevision = updated.active?.record.updatedAt
        }
        if actionProgramID == original.program.id { actionProgramID = updated.program.id }
        guard var revisions = actionProgramRevisions else { return }
        let previous = Dictionary(original.programs.map { ($0.id, $0.record.updatedAt) }, uniquingKeysWith: { first, _ in first })
        let programs = updated.programs.filter { !$0.record.isDeleted }
        for program in programs where previous[program.id] == revisions[program.id] {
            revisions[program.id] = program.record.updatedAt
        }
        actionProgramRevisions = revisions
        var names = actionProgramIDsByName ?? [:]
        for (name, id) in Self.unambiguousProgramNames(programs) where names[name] == nil && previous[id] != revisions[id] {
            names[name] = id
        }
        actionProgramIDsByName = names
    }

    package func validateActionContext(_ actions: [CoachAction], in log: TrainingLog,
                                       now: Date, calendar: Calendar = .current) throws {
        let historyKinds: Set<CoachActionKind> = [.editWorkoutLog, .deleteWorkoutLog, .saveWorkoutLogSet, .deleteWorkoutLogSet, .addWorkoutLogExercise, .editWorkoutLogExercise, .deleteWorkoutLogExercise]
        for action in actions {
            if [.editLibraryExercise, .deleteLibraryExercise].contains(action.kind), let id = action.entryID, let revision = actionLibraryRevisions?[id],
               log.definition(matching: id.uuidString)?.record.updatedAt != revision {
                throw FileFormatError.message("This library exercise changed. Ask Coach to prepare the edit again.")
            }
            if let id = action.entryID, historyKinds.contains(action.kind), let revision = actionHistoryRevisions?[id],
               log.visibleHistory.first(where: { $0.id == id })?.record.updatedAt != revision {
                throw FileFormatError.message("This saved workout changed. Ask Coach to prepare the edit again.")
            }
            if action.kind == .editMeasurement, let id = action.entryID, let revision = actionMetricRevisions?[id],
               log.metrics.first(where: { $0.id == id && !$0.record.isDeleted })?.record.updatedAt != revision {
                throw FileFormatError.message("This measurement changed. Ask Coach to prepare the edit again.")
            }
        }
        if let actionNutrientCatalog, actions.contains(where: { [.addNutrient, .editNutrient, .deleteNutrient, .logNutrition, .editNutrition].contains($0.kind) }), actionNutrientCatalog != log.nutrients {
            throw FileFormatError.message("Tracked nutrients or units changed. Ask Coach to prepare this action again.")
        }
        if let actionEquipmentState, actions.contains(where: { [.saveEquipmentProfile, .selectEquipmentProfile, .deleteEquipmentProfile].contains($0.kind) }), actionEquipmentState != log.equipmentActionState {
            throw FileFormatError.message("Equipment locations changed after Coach prepared this action. Prepare it again.")
        }
        if actions.contains(where: \.targetsActiveWorkout), actionWorkoutID != log.active?.id {
            throw FileFormatError.message("The active workout has changed. Ask Coach to prepare this again.")
        }
        if let actionRestTimer, actions.contains(where: { $0.kind == .adjustRest || $0.kind == .stopRest }),
           actionRestTimer.deadline != log.restDeadline {
            throw FileFormatError.message("The rest timer changed. Ask Coach to prepare the timer action again.")
        }
        if let actionWorkoutRevision,
           actions.contains(where: { [.setSuperset, .removeSessionExercise, .undoSet, .discardWorkout, .setWorkoutNote, .setExerciseNote, .setAutomaticRest, .setSetSuggestion].contains($0.kind) || ($0.kind == .logSet && $0.useSetDefaults == true) || ($0.kind == .changeWorkout && ($0.day == nil || DayKey.date(from: $0.day!, calendar: calendar).map { calendar.isDate($0, inSameDayAs: now) } == true)) }),
           actionWorkoutRevision != log.active?.record.updatedAt {
            throw FileFormatError.message("Sets were added or changed after Coach prepared this action. Prepare it again to review the latest workout.")
        }
        if actions.contains(where: \.targetsActiveProgram), actionProgramID != log.program.id {
            throw FileFormatError.message("The active program has changed. Ask Coach to prepare this again.")
        }
        if actions.contains(where: { $0.kind.dependsOnCurrentDay && $0.day == nil && !($0.kind == .deleteMeasurement && $0.entryID != nil) }),
           actionDay != DayKey.string(from: now, calendar: calendar) {
            throw FileFormatError.message("The date has changed. Ask Coach to prepare this again with a date.")
        }
        try validateProgramEdits(actions, in: log)
    }

    private func validateProgramEdits(_ actions: [CoachAction], in log: TrainingLog) throws {
        guard let revisions = actionProgramRevisions else { return }
        var createdOrRenamed = Set<String>()
        for action in actions {
            let selectsNamedProgram = [.switchProgram, .duplicateProgram, .deleteProgram, .setProgramLock].contains(action.kind)
            if (action.kind == .setSuperset && action.permanent == true) || action.kind.editsProgram || ([.setExerciseNote,.setAutomaticRest].contains(action.kind) && (action.program != nil || action.step != nil || action.permanent == true)) || action.kind == .changeWorkout || (action.kind == .setWorkoutDefaults && action.step != nil) || selectsNamedProgram {
                let selector = selectsNamedProgram ? action.name ?? action.program : action.program
                let id = selector.flatMap(UUID.init(uuidString:)) ?? selector.flatMap { actionProgramIDsByName?[$0.lowercased()] }
                    ?? (selector == nil ? actionProgramID : nil)
                if let id {
                    guard let current = log.programs.first(where: { $0.id == id && !$0.record.isDeleted }),
                          revisions[id] == current.record.updatedAt,
                          selector.map({ $0.caseInsensitiveCompare(current.name) == .orderedSame
                              || $0.caseInsensitiveCompare(current.id.uuidString) == .orderedSame }) ?? true else {
                        throw FileFormatError.message("This program has changed since Coach prepared the action. Ask Coach to prepare it again.")
                    }
                } else if let selector, !createdOrRenamed.contains(selector.lowercased()) {
                    throw FileFormatError.message("This program was unavailable when Coach prepared the action. Ask Coach to prepare it again.")
                }
            }
            if let name = action.name {
                if action.kind == .createProgram || action.kind == .editProgram { createdOrRenamed.insert(name.lowercased()) }
                if action.kind == .duplicateProgram { createdOrRenamed.insert(name.lowercased() + " copy") }
            }
        }
    }

    private static func unambiguousProgramNames(_ programs: [Program]) -> [String: UUID] {
        let names = Dictionary(grouping: programs, by: { $0.name.lowercased() })
        return names.compactMapValues { $0.count == 1 ? $0.first?.id : nil }
    }
}
