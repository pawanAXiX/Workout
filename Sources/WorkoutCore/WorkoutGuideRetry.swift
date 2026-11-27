package struct WorkoutGuideRetry: Codable, Sendable {
    package let scope: WorkoutVideoScope
    package private(set) var exercises: [String]

    package init(scope: WorkoutVideoScope, exercises: [String]) {
        self.scope = scope
        var seen = Set<String>()
        self.exercises = exercises.filter {
            let key = Exercise.key($0)
            return !key.isEmpty && seen.insert(key).inserted
        }
    }

    package mutating func markComplete(_ exercise: String) {
        let key = Exercise.key(exercise)
        exercises.removeAll { Exercise.key($0) == key }
    }
}
