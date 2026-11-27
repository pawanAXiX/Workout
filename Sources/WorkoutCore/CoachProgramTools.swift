import Foundation

extension Program {
    package static func starter(named name: String = "New program") -> Program {
        Program(name: name, steps: [
            .init(id: 3, name: "Workout", focus: "", exercises: [.init("New exercise", 3, 8, 12)])
        ])
    }
}

extension TrainingLog {
    package func program(matching selector: String?) throws -> Program {
        guard let selector else { return program }
        let matches = programs.filter {
            !$0.record.isDeleted && ($0.id.uuidString.caseInsensitiveCompare(selector) == .orderedSame
                || $0.name.caseInsensitiveCompare(selector) == .orderedSame)
        }
        guard matches.count == 1, let program = matches.first else {
            throw FileFormatError.message("Choose one saved program by exact name or ID.")
        }
        return program
    }

}

extension CoachAction {
    package func selectedProgram(in log: TrainingLog) throws -> Program {
        try log.program(matching: program ?? (screen == .programEditor ? name : nil))
    }

    package func selectedStep(in program: Program) throws -> Int {
        let matches = program.steps.indices.filter {
            program.steps[$0].id.uuidString.caseInsensitiveCompare(step ?? "") == .orderedSame
                || program.steps[$0].name.caseInsensitiveCompare(step ?? "") == .orderedSame
        }
        guard matches.count == 1, let index = matches.first else {
            throw FileFormatError.message("Choose one cycle step by exact name or ID.")
        }
        return index
    }

    package func selectedLift(in step: TrainingSession) throws -> Int {
        let matches = step.exercises.indices.filter {
            step.exercises[$0].matchesIdentity(exercise ?? "")
        }
        guard matches.count == 1, let index = matches.first else {
            throw FileFormatError.message("Choose one exercise in that step by exact name or ID.")
        }
        return index
    }

    func editTrainingProgram(in log: inout TrainingLog, on date: Date) throws -> String {
        if kind == .createProgram { return try installProgramDraft(makeProgramDraft(), in: &log, on: date) }

        var draft = try selectedProgram(in: log)
        switch kind {
        case .editProgram:
            if let name { draft.name = name }
            if let closedDays { draft.closedDays = Set(closedDays) }
            if let deloadEveryWeeks { draft.deloadEveryWeeks = deloadEveryWeeks }
            if let skipRestAfterClosedDay { draft.skipRestAfterClosedDay = skipRestAfterClosedDay }
        case .addProgramStep:
            let isRest = restStep == true
            var step = TrainingSession(id: 3, name: name ?? "", focus: focus ?? (isRest ? "Recovery" : ""),
                                       symbol: isRest ? "moon.zzz" : "dumbbell",
                                       exercises: isRest ? [] : [prescribed(Exercise(exercise ?? "New exercise", 3, 8, 12), on: date)],
                                       note: note)
            if let variant, !isRest { step.variant = variant }
            draft.steps.insert(step, at: try insertionIndex(count: draft.steps.count))
        case .editProgramStep, .moveProgramStep, .removeProgramStep,
             .addProgramExercise, .editProgramExercise, .moveProgramExercise, .removeProgramExercise:
            let index = try selectedStep(in: draft)
            switch kind {
            case .removeProgramStep: draft.steps.remove(at: index)
            case .moveProgramStep:
                let item = draft.steps.remove(at: index)
                draft.steps.insert(item, at: try insertionIndex(count: draft.steps.count))
            default:
                try editStep(&draft.steps[index], library:log.availableExercises, on: date)
            }
        default: throw FileFormatError.message("Choose a program editing tool.")
        }
        guard draft.isValid else {
            throw FileFormatError.message("Check the editor limits. Keep at least one workout and one valid exercise per workout, at least one open gym day, and a deload interval of 6–8 weeks.")
        }
        log.saveProgram(draft, on: date)
        return "Saved changes to \(draft.name)."
    }

    package func savingReviewedProgram(_ reviewed: Program, to original: TrainingLog, on date: Date = .now) throws -> (TrainingLog, String) {
        var log = original
        let summary = try installProgramDraft(reviewed, in: &log, on: date)
        return (log, summary)
    }

    private func installProgramDraft(_ source: Program, in log: inout TrainingLog, on date: Date) throws -> String {
        guard kind == .createProgram, source.isValid,
              !source.steps.flatMap(\.exercises).contains(where: { Exercise.key($0.name) == "newexercise" }) else {
            throw FileFormatError.message("Give the program a name and finish entering the exercises in each workout.")
        }
        var draft = source
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !log.programs.contains(where: {
            $0.id == draft.id || (!$0.record.isDeleted && $0.name.caseInsensitiveCompare(draft.name) == .orderedSame)
        }) else {
            throw FileFormatError.message("A program named \(draft.name) already exists. Choose a different name.")
        }
        log.saveProgram(draft, on: date)
        if activateProgram == true { log.switchProgram(to:draft.id,now:date) }
        return activateProgram == true ? "Saved and selected \(draft.name)." : "Saved \(draft.name) to Programs."
    }

    private func editStep(_ step: inout TrainingSession, library:[Exercise], on date: Date) throws {
        switch kind {
        case .editProgramStep:
            if let name { step.name = name }
            if let focus { step.focus = focus }
            if let note { step.note = note.isEmpty ? nil : note }
            if let variant, !step.isRest { step.variant = variant }
        case .addProgramExercise:
            guard !step.isRest else { throw FileFormatError.message("Choose a workout step to add an exercise.") }
            let selector = exercise ?? name ?? ""
            let base:Exercise
            if let existing = library.first(where:{$0.matchesIdentity(selector)}) { base = existing }
            else {
                guard exercise == nil, !Exercise.key(selector).isEmpty else { throw FileFormatError.message("Choose a library exercise ID or supply a new exercise name.") }
                base = Exercise(selector,3,8,12)
            }
            let item = prescribed(base,on:date)
            let destination = try insertionIndex(count:step.exercises.count)
            try step.addPlannedExercise(item)
            step.exercises.insert(step.exercises.removeLast(),at:destination)
        default:
            let index = try selectedLift(in: step)
            switch kind {
            case .editProgramExercise:
                var item = step.exercises[index]
                if let name, item.name != name {
                    item.aliases.formUnion(item.keys)
                    item.name = name
                }
                step.exercises[index] = prescribed(item, on: date)
            case .removeProgramExercise: step.exercises.remove(at: index)
            case .moveProgramExercise:
                let item = step.exercises.remove(at: index)
                step.exercises.insert(item, at: try insertionIndex(count: step.exercises.count))
            default: throw FileFormatError.message("Choose an exercise editing tool.")
            }
        }
        step.record.touch(date)
        step.templateRecord.touch(date)
    }

    func prescribed(_ original: Exercise, on date: Date) -> Exercise {
        var item = original
        if let category {
            if item.restSeconds == item.category.restSeconds { item.restSeconds = category.restSeconds }
            item.category = category
        }
        if let recommendedReps { item.recommendedReps = recommendedReps }
        if let sets { item.sets = sets }
        if let low { item.low = low }
        if let high { item.high = high }
        if let restSeconds { item.restSeconds = restSeconds }
        if let perLeg { item.perLeg = perLeg }
        if let muscles { item.muscles = Muscle.allCases.filter(muscles.contains) }
        item.record.touch(date)
        return item
    }

    private func insertionIndex(count: Int) throws -> Int {
        guard let position else { return count }
        guard (1...(count + 1)).contains(position) else {
            throw FileFormatError.message("Choose a position from 1 to \(count + 1).")
        }
        return position - 1
    }
}
