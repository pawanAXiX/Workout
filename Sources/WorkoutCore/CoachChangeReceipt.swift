import Foundation

package struct CoachChangeReceipt: Codable, Sendable {
    package struct Step: Codable, Sendable, Identifiable {
        package var id: UUID
        package var name: String
        package var before: [ExerciseSpec]
        package var after: [ExerciseSpec]
    }
    package let programName: String
    package let date: Date
    package let rationale: String?
    package let steps: [Step]
    package let previousDeload: Int
    package let nextDeload: Int
    package init(before: Program, after: Program, reason: String?, date: Date) {
        programName = before.name
        self.date = date
        rationale = reason
        previousDeload = before.deloadEveryWeeks
        nextDeload = after.deloadEveryWeeks
        steps = before.steps.compactMap { old in
            guard let new = after.steps.first(where: { $0.id == old.id }) else { return nil }
            let a = old.exercises.map(ExerciseSpec.init), b = new.exercises.map(ExerciseSpec.init)
            guard a != b else { return nil }
            return Step(id: old.id, name: old.name, before: a, after: b)
        }
    }
}
