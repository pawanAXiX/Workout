import Foundation

package enum StarterProgram {
    /// Builds a reviewable weekly sequence, not an automatically activated program.
    package static func make(preferences: TrainingPreferences, days: Int) -> Program? {
        guard preferences.isValid, (2...4).contains(days) else { return nil }
        let options: [[String]] = [
            ["Barbell Bench Press", "Dumbbell Bench Press", "Pec Deck", "Cable Fly", "Push-Up"],
            ["Back Squat", "Leg Press", "Leg Extension", "Glute Bridge"],
            ["Barbell Row", "One-Arm Dumbbell Row", "Seated Cable Row", "Lat Pulldown"],
            ["Romanian Deadlift", "Seated Leg Curl", "Glute Bridge"],
            ["Overhead Press", "Dumbbell Shoulder Press", "Cable Lateral Raise"],
            ["Plank", "Cable Crunch"]
        ]
        let profile = EquipmentProfile(name: "Starter", equipment: preferences.equipment)
        var picked = Set<String>()
        let lifts = options.compactMap { names in
            names.compactMap(ExerciseCatalog.find(name:)).first {
                ExerciseEquipment.compatibility($0, profile: profile) == .available && !picked.contains($0.name)
            }.map { lift in
                picked.insert(lift.name)
                return lift
            }
        }
        guard !lifts.isEmpty else { return nil }
        var steps: [TrainingSession] = []
        for day in 0..<7 {
            let positions = (0..<days).map { $0 * 7 / days }
            if let index = positions.firstIndex(of: day) {
                var exercises = lifts.map { lift in
                    var copy = lift
                    copy.definitionID = lift.exerciseID
                    copy.record = Record()
                    copy.sets = preferences.experience == .beginner ? 2 : 3
                    if preferences.goal == .strength && lift.category == .compound { copy.low = 5; copy.high = 8 }
                    return copy
                }
                if preferences.durationMinutes < 45 { exercises = Array(exercises.prefix(4)) }
                steps.append(TrainingSession(id: index, name: "Full body \(index + 1)", focus: "Starter session", exercises: exercises))
            } else {
                steps.append(TrainingSession(name: "Rest", focus: "Rest day", symbol: "moon.zzz", exercises: []))
            }
        }
        var program = Program(name: "My starter program", steps: steps)
        program.closedDays = []
        return program.isValid ? program : nil
    }
}
