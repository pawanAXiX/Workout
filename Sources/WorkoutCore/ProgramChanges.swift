import Foundation

package struct ExerciseSpec: Codable, Equatable, Sendable {
    package var name: String
    package var sets: Int
    package var repsMin: Int
    package var repsMax: Int
    package var restSeconds: Int?
    package var category: String?
    package var perLeg: Bool?
    package var muscleGroups: [String]?

    package init(_ exercise: Exercise) {
        name = exercise.name; sets = exercise.sets; repsMin = exercise.low; repsMax = exercise.high
        restSeconds = exercise.restSeconds; category = exercise.category.rawValue.lowercased()
        perLeg = exercise.perLeg; muscleGroups = ExerciseCatalog.muscles(for: exercise).map(\.rawValue)
    }
}

package struct ExerciseFields: Codable, Equatable, Sendable {
    package var sets: Int?
    package var repsMin: Int?
    package var repsMax: Int?
    package var restSeconds: Int?
    package var category: String?
    package var perLeg: Bool?
    package var muscleGroups: [String]?
}

package struct ProgramChange: Codable, Equatable, Sendable {
    package var op: String
    package var step: String?
    package var exercise: String?
    package var position: Int?
    package var new: ExerciseSpec?
    package var with: ExerciseSpec?
    package var fields: ExerciseFields?
    package var weeks: Int?
}

package struct ChangeProposal: Codable, Equatable, Sendable {
    package var version: Int
    package var title: String
    package var reason: String?
    package var changes: [ProgramChange]
}

package struct ParsedAdvice: Sendable {
    package var displayText: String
    package var blocks: [String]
    package var proposal: ChangeProposal? {
        blocks.first.flatMap { try? JSONDecoder().decode(ChangeProposal.self, from: Data($0.utf8)) }
    }
}

package enum ProgramChanges {
    package static func extract(_ text: String) -> ParsedAdvice {
        var blocks: [String] = []
        var visible = ""
        var rest = Substring(text)
        let open = String(repeating: "`", count: 3) + "myworkout-change"
        let fence = String(repeating: "`", count: 3)
        while let range = rest.range(of: open) {
            visible += rest[..<range.lowerBound]
            let after = rest[range.upperBound...]
            guard let end = after.range(of: fence) else { rest = ""; break }
            blocks.append(String(after[..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines))
            rest = after[end.upperBound...]
        }
        visible += rest
        return ParsedAdvice(displayText: visible.trimmingCharacters(in: .whitespacesAndNewlines), blocks: blocks)
    }

    package static func validate(_ proposal: ChangeProposal, program: Program) -> [String] {
        do { _ = try applying(proposal, to: program); return [] }
        catch { return [error.localizedDescription] }
    }

    package static func applying(_ proposal: ChangeProposal, to program: Program) throws -> Program {
        guard proposal.version == 1, (1...6).contains(proposal.changes.count), !proposal.title.isEmpty else {
            throw FileFormatError.message("A suggestion must have version 1 and one to six changes.")
        }
        var edited = program
        for change in proposal.changes {
            if change.op == "set_deload_interval" {
                guard let weeks = change.weeks, (6...8).contains(weeks) else {
                    throw FileFormatError.message("The deload interval must be six to eight weeks.")
                }
                edited.deloadEveryWeeks = weeks
                continue
            }
            guard let title = change.step else { throw FileFormatError.message("A workout step is missing.") }
            let matching = edited.steps.indices.filter { normalized(edited.steps[$0].name) == normalized(title) }
            guard matching.count == 1, let step = matching.first, !edited.steps[step].isRest else {
                throw FileFormatError.message("Choose one existing workout step named \(title).")
            }
            var lifts = edited.steps[step].exercises
            func liftIndex() throws -> Int {
                guard let name = change.exercise else { throw FileFormatError.message("An exercise name is missing.") }
                let matches = lifts.indices.filter { normalized(lifts[$0].name) == normalized(name) }
                guard matches.count == 1, let index = matches.first else {
                    throw FileFormatError.message("Choose one existing exercise named \(name) in \(title).")
                }
                return index
            }
            switch change.op {
            case "add_exercise":
                guard let spec = change.new else { throw FileFormatError.message("The new exercise details are missing.") }
                let lift = try exercise(spec)
                guard !lifts.contains(where: { normalized($0.name) == normalized(lift.name) }) else {
                    throw FileFormatError.message("\(lift.name) already exists in \(title).")
                }
                let position = change.position ?? lifts.count
                guard (0...lifts.count).contains(position) else { throw FileFormatError.message("The exercise position is out of range.") }
                lifts.insert(lift, at: position)
            case "remove_exercise":
                lifts.remove(at: try liftIndex())
            case "replace_exercise":
                let index = try liftIndex()
                guard let spec = change.with else { throw FileFormatError.message("Replacement exercise details are missing.") }
                var replacement = try exercise(spec)
                guard !lifts.enumerated().contains(where: { $0.offset != index && normalized($0.element.name) == normalized(replacement.name) }) else {
                    throw FileFormatError.message("The replacement is already in this workout.")
                }
                replacement.aliases.formUnion(lifts[index].keys)
                replacement.record = lifts[index].record
                replacement.record.touch()
                lifts[index] = replacement
            case "update_exercise":
                let index = try liftIndex()
                guard let fields = change.fields else { throw FileFormatError.message("There are no exercise fields to update.") }
                var spec = ExerciseSpec(lifts[index])
                spec.sets = fields.sets ?? spec.sets
                spec.repsMin = fields.repsMin ?? spec.repsMin
                spec.repsMax = fields.repsMax ?? spec.repsMax
                spec.restSeconds = fields.restSeconds ?? spec.restSeconds
                spec.category = fields.category ?? spec.category
                spec.perLeg = fields.perLeg ?? spec.perLeg
                spec.muscleGroups = fields.muscleGroups ?? spec.muscleGroups
                var updated = try exercise(spec)
                updated.definitionID = lifts[index].definitionID
                updated.note = lifts[index].note
                updated.automaticRest = lifts[index].automaticRest
                updated.supersetID = lifts[index].supersetID
                updated.setDefaults = lifts[index].setDefaults
                updated.suggestionReps = lifts[index].suggestionReps
                updated.suggestionWeightKg = lifts[index].suggestionWeightKg
                updated.recommendedReps = lifts[index].recommendedReps
                updated.isOptional = lifts[index].isOptional
                updated.isExtra = lifts[index].isExtra
                updated.record = lifts[index].record
                updated.machineWeightIncrement = lifts[index].machineWeightIncrement
                updated.record.touch()
                updated.aliases = lifts[index].aliases
                lifts[index] = updated
            case "move_exercise":
                let index = try liftIndex()
                guard let position = change.position, (0...lifts.count).contains(position) else {
                    throw FileFormatError.message("The exercise position is out of range.")
                }
                let lift = lifts.remove(at: index)
                lifts.insert(lift, at: min(position, lifts.count))
            default: throw FileFormatError.message("Unsupported change: \(change.op).")
            }
            edited.steps[step].exercises = lifts
            edited.steps[step].templateRecord.touch()
        }
        guard edited.isValid, edited.steps.allSatisfy({ $0.isRest || (1...30).contains($0.setCount) }) else {
            throw FileFormatError.message("Every workout must keep between one and thirty working sets.")
        }
        edited.record.touch()
        return edited
    }

    private static func exercise(_ spec: ExerciseSpec) throws -> Exercise {
        guard !normalized(spec.name).isEmpty, (1...10).contains(spec.sets),
              (1...50).contains(spec.repsMin), (spec.repsMin...50).contains(spec.repsMax),
              let rest = spec.restSeconds, (15...600).contains(rest),
              let category = spec.category, ["compound", "isolation"].contains(category),
              let groupNames = spec.muscleGroups, !groupNames.isEmpty else {
            throw FileFormatError.message("Check the exercise name, sets (1–10), reps (1–50), rest (15–600 seconds), category, and muscles.")
        }
        let muscles = try groupNames.map { name in
            let key = normalized(name)
            // Older Coach prompts used this name for the existing Back group.
            if key == "lower back" { return Muscle.back }
            guard let muscle = Muscle.allCases.first(where: { normalized($0.rawValue) == key }) else {
                throw FileFormatError.message("Unknown muscle group: \(name).")
            }
            return muscle
        }
        var lift = Exercise(spec.name, spec.sets, spec.repsMin, spec.repsMax,
                            compound: category == "compound", perLeg: spec.perLeg ?? false, muscles: muscles)
        lift.restSeconds = rest
        return lift
    }

    package static func summary(_ proposal: ChangeProposal) -> [String] {
        proposal.changes.map { change in
            let step = change.step ?? "Program"
            switch change.op {
            case "add_exercise": return "\(step): add \(change.new?.name ?? "exercise") — \(change.new?.sets ?? 0) × \(change.new?.repsMin ?? 0)–\(change.new?.repsMax ?? 0)"
            case "remove_exercise": return "\(step): remove \(change.exercise ?? "exercise")"
            case "replace_exercise": return "\(step): replace \(change.exercise ?? "exercise") with \(change.with?.name ?? "exercise")"
            case "move_exercise": return "\(step): move \(change.exercise ?? "exercise") to position \((change.position ?? 0) + 1)"
            case "set_deload_interval": return "Deload every \(change.weeks ?? 0) weeks"
            default: return "\(step): update \(change.exercise ?? "exercise")"
            }
        }
    }

    private static func normalized(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
}
