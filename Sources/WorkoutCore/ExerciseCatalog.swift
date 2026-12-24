import Foundation

package enum ExerciseCatalog {
    package static let exercises: [Exercise] = [
        .init("Barbell Bench Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.chest, .triceps, .shoulders]),
        .init("Dumbbell Bench Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.chest, .triceps, .shoulders]),
        .init("Incline Dumbbell Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.chest, .shoulders, .triceps]),
        .init("Incline Barbell Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.chest, .shoulders, .triceps]),
        .init("Push-Up", 3, 8, 12, compound: true, perLeg: false, muscles: [.chest, .triceps, .shoulders]),
        .init("Dips", 3, 8, 12, compound: true, perLeg: false, muscles: [.chest, .triceps, .shoulders]),
        .init("Cable Fly", 3, 8, 12, compound: false, perLeg: false, muscles: [.chest]),
        .init("Pec Deck", 3, 8, 12, compound: false, perLeg: false, muscles: [.chest]),
        .init("Pull-Up", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .biceps]),
        .init("Chin-Up", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .biceps]),
        .init("Lat Pulldown", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .biceps]),
        .init("Barbell Row", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .biceps, .shoulders]),
        .init("Seated Cable Row", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .biceps]),
        .init("One-Arm Dumbbell Row", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .biceps]),
        .init("Chest-Supported Row", 3, 8, 12, compound: true, perLeg: false, muscles: [.back, .shoulders, .biceps]),
        .init("Straight-Arm Pulldown", 3, 8, 12, compound: false, perLeg: false, muscles: [.back]),
        .init("Face Pull", 3, 8, 12, compound: false, perLeg: false, muscles: [.shoulders, .back]),
        .init("Reverse Pec Deck", 3, 8, 12, compound: false, perLeg: false, muscles: [.shoulders, .back]),
        .init("Shrug", 3, 8, 12, compound: false, perLeg: false, muscles: [.back]),
        .init("Deadlift", 3, 8, 12, compound: true, perLeg: false, muscles: [.hamstrings, .glutes, .back]),
        .init("Romanian Deadlift", 3, 8, 12, compound: true, perLeg: false, muscles: [.hamstrings, .glutes, .back]),
        .init("Hyperextension", 3, 8, 12, compound: false, perLeg: false, muscles: [.back, .glutes, .hamstrings]),
        .init("Good Morning", 3, 8, 12, compound: true, perLeg: false, muscles: [.hamstrings, .glutes, .back]),
        .init("Overhead Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.shoulders, .triceps]),
        .init("Dumbbell Shoulder Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.shoulders, .triceps]),
        .init("Arnold Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.shoulders, .triceps]),
        .init("Lateral Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.shoulders]),
        .init("Cable Lateral Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.shoulders]),
        .init("Front Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.shoulders]),
        .init("Rear Delt Fly", 3, 8, 12, compound: false, perLeg: false, muscles: [.shoulders]),
        .init("Barbell Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Dumbbell Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Hammer Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Preacher Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Incline Dumbbell Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Cable Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Triceps Pushdown", 3, 8, 12, compound: false, perLeg: false, muscles: [.triceps]),
        .init("Overhead Triceps Extension", 3, 8, 12, compound: false, perLeg: false, muscles: [.triceps]),
        .init("Skull Crusher", 3, 8, 12, compound: false, perLeg: false, muscles: [.triceps]),
        .init("Close-Grip Bench Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.triceps, .chest, .shoulders]),
        .init("Wrist Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.biceps]),
        .init("Back Squat", 3, 8, 12, compound: true, perLeg: false, muscles: [.quads, .glutes, .hamstrings]),
        .init("Front Squat", 3, 8, 12, compound: true, perLeg: false, muscles: [.quads, .glutes]),
        .init("Leg Press", 3, 8, 12, compound: true, perLeg: false, muscles: [.quads, .glutes, .hamstrings]),
        .init("Hack Squat", 3, 8, 12, compound: true, perLeg: false, muscles: [.quads, .glutes]),
        .init("Bulgarian Split Squat", 3, 8, 12, compound: true, perLeg: true, muscles: [.quads, .glutes]),
        .init("Walking Lunge", 3, 8, 12, compound: true, perLeg: true, muscles: [.quads, .glutes, .hamstrings]),
        .init("Step-Up", 3, 8, 12, compound: true, perLeg: true, muscles: [.quads, .glutes]),
        .init("Leg Extension", 3, 8, 12, compound: false, perLeg: false, muscles: [.quads]),
        .init("Lying Leg Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.hamstrings]),
        .init("Seated Leg Curl", 3, 8, 12, compound: false, perLeg: false, muscles: [.hamstrings]),
        .init("Hip Thrust", 3, 8, 12, compound: true, perLeg: false, muscles: [.glutes, .hamstrings]),
        .init("Glute Bridge", 3, 8, 12, compound: true, perLeg: false, muscles: [.glutes, .hamstrings]),
        .init("Hip Abduction Machine", 3, 8, 12, compound: false, perLeg: false, muscles: [.glutes]),
        .init("Hip Adduction Machine", 3, 8, 12, compound: false, perLeg: false, muscles: [.quads]),
        .init("Standing Calf Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.calves]),
        .init("Seated Calf Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.calves]),
        .init("Cable Crunch", 3, 8, 12, compound: false, perLeg: false, muscles: [.core]),
        .init("Hanging Knee Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.core]),
        .init("Hanging Leg Raise", 3, 8, 12, compound: false, perLeg: false, muscles: [.core]),
        .init("Ab Wheel Rollout", 3, 8, 12, compound: false, perLeg: false, muscles: [.core]),
        .init("Plank", 3, 8, 12, compound: false, perLeg: false, muscles: [.core])
    ]

    package static func find(name: String) -> Exercise? {
        let key = Exercise.key(name)
        if let exact = exercises.first(where: { Exercise.key($0.name) == key }) { return exact }
        func simplified(_ name: String) -> String {
            let words = name.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
            return Exercise.key(words.filter { !["dumbbell", "barbell", "cable", "machine"].contains($0) }.joined(separator: " "))
        }
        let simplifiedName = simplified(name)
        let matches = exercises.filter { simplified($0.name) == simplifiedName }
        return matches.count == 1 ? matches[0] : nil
    }

    package static func muscles(for exercise: Exercise) -> [Muscle] {
        exercise.muscles.isEmpty ? find(name: exercise.name)?.muscles ?? [] : exercise.muscles
    }

    package static func muscleCaption(for exercise: Exercise) -> String? {
        let muscles = muscles(for: exercise)
        guard !muscles.isEmpty else { return nil }
        let caption = muscles.prefix(3).map(\.rawValue).joined(separator: " · ")
        return caption + (muscles.count > 3 ? " +\(muscles.count - 3)" : "")
    }

    package static func muscleAccessibility(for exercise: Exercise) -> String {
        "Targets " + muscles(for: exercise).map { $0.rawValue.lowercased() }.formatted(.list(type: .and)) + "."
    }
}

extension TrainingLog {
    package var availableExercises: [Exercise] {
        var seen: Set<UUID> = []
        let hidden = Set((exerciseDefinitions ?? []).filter { $0.record.isDeleted }.map(\.id))
        let definitions = (exerciseDefinitions ?? []).map { value in
            var lift = Exercise(value.name, 3, 8, 12, compound: value.category == .compound, muscles: value.muscles)
            lift.definitionID = value.id
            return lift
        }
        return (programs.filter { !$0.record.isDeleted }.flatMap(\.steps).flatMap(\.exercises)
                + unfinishedWorkouts.flatMap { $0.session.exercises } + visibleHistory.reversed().flatMap { $0.session.exercises }
                + ExerciseCatalog.exercises + TrainingPlan.alternatives + definitions)
            .map { source in
                var lift = source
                if let canonical = definition(matching: source.definitionID?.uuidString ?? source.name) {
                    lift.definitionID = canonical.id
                    lift.name = canonical.name
                    lift.category = canonical.category
                    lift.muscles = canonical.muscles
                }
                return lift
            }.filter { !hidden.contains($0.exerciseID) && seen.insert($0.exerciseID).inserted }
    }

    package func canAddExtra(_ exercise: Exercise) -> Bool {
        guard let active, active.session.exercises.count < 40 else { return false }
        return !Exercise.key(exercise.name).isEmpty && !exercise.muscles.isEmpty
            && exercise.hasValidPrescription
            && !active.session.exercises.contains { $0.exerciseID == exercise.exerciseID }
    }

    @discardableResult
    package mutating func addExtra(_ exercise: Exercise, permanently: Bool) -> String? {
        guard canAddExtra(exercise), var entry = active else { return nil }
        var extra = exercise
        extra.record = Record()
        extra.supersetID = nil
        extra.isOptional = true
        extra.isExtra = true
        entry.session.exercises.append(extra)
        entry.record.touch()
        active = entry
        if permanently, let step = program.steps.firstIndex(where: { $0.id == entry.session.id }) {
            var updated = program
            var planned = extra
            planned.isOptional = nil
            planned.isExtra = nil
            planned.sets = 3
            updated.steps[step].exercises.append(planned)
            updated.steps[step].templateRecord.touch()
            saveProgram(updated)
        }
        return extra.id
    }

    package mutating func setMuscles(_ muscles: [Muscle], exerciseID: String, sessionID: UUID? = nil, definitionID: UUID? = nil) {
        guard !muscles.isEmpty else { return }
        func matches(_ lift: Exercise) -> Bool {
            lift.id == exerciseID && (definitionID == nil || lift.exerciseID == definitionID)
        }
        if let sessionID {
            for index in history.indices where history[index].id == sessionID {
                if let lift = history[index].session.exercises.firstIndex(where: matches) {
                    history[index].session.exercises[lift].muscles = muscles
                    history[index].record.touch()
                }
            }
            return
        }
        if var entry = active, let lift = entry.session.exercises.firstIndex(where: matches) {
            entry.session.exercises[lift].muscles = muscles
            entry.record.touch()
            active = entry
        }
        var updated = program
        var changed = false
        for step in updated.steps.indices {
            if let lift = updated.steps[step].exercises.firstIndex(where: matches) {
                updated.steps[step].exercises[lift].muscles = muscles
                updated.steps[step].exercises[lift].record.touch()
                changed = true
            }
        }
        if changed { saveProgram(updated) }

    }
}
