import Foundation

package enum TrainingPlan {
    package static let revision = 3
    package static let sessions = previousSessions.map(upgrade)

    static let previousSessions: [TrainingSession] = seed.enumerated().map { order, step in
        var step = step
        step.record = seedRecord(1, order)
        step.templateRecord = seedRecord(2, order)
        for index in step.exercises.indices {
            let name = step.exercises[index].name
            step.exercises[index].muscles = muscles[name, default: []]
            step.exercises[index].record = seedRecord(3, order * 100 + index)
        }
        return step
    }

    private static func seedRecord(_ type: Int, _ index: Int) -> Record {
        let uuid = String(format: "4f7877aa-505d-421e-%04d-%012d", type, index)
        var record = Record(id: UUID(uuidString: uuid)!)
        record.updatedAt = .distantPast
        return record
    }

    static func upgrade(_ step: TrainingSession) -> TrainingSession {
        guard let old = previousSessions.first(where: { $0.id == step.id }) else { return step }
        var updated = step
        let slot = previousSessions.firstIndex { $0.id == step.id }
        let prescriptions: [String: (sets: Int, reps: ClosedRange<Int>)]
        switch slot {
        case 1:
            prescriptions = ["Seated Cable Row": (2, 10...12)]
        case 3:
            prescriptions = ["Preacher Curl Machine": (2, 10...12), "Close-Grip Bench Press": (2, 8...10),
                             "Rope Triceps Pushdown": (2, 10...12)]
        case 4:
            prescriptions = [:]
            if step.note == old.note {
                updated.note = "Take a day off from lifting. Light walking or gentle mobility is fine. Prioritize sleep, food and hydration."
            }
        case 5:
            prescriptions = [:]
            let canRemove = updated.exercises.count > 1
            updated.exercises.removeAll { lift in
                guard let original = old.exercises.first(where: { $0.id == lift.id && $0.name == "Reverse Pec Deck" })
                else { return false }
                return samePrescription(lift, original) && canRemove
            }
            if step.focus == old.focus { updated.focus = "Front & side delts, plus chest" }
            if step.note == old.note { updated.note = "Rear-delt work stays on Pull B to give your shoulders time to recover." }
        case 7:
            prescriptions = ["Romanian Deadlift": (3, 8...10)]
            if step.note == old.note {
                updated.note = "Keep the Romanian Deadlift controlled. Stop before your lower-back position or technique changes."
            }
        default:
            prescriptions = [:]
        }
        for index in updated.exercises.indices {
            let lift = updated.exercises[index]
            guard let target = prescriptions[lift.name],
                  let original = old.exercises.first(where: { $0.id == lift.id && $0.name == lift.name }) else { continue }
            if lift.sets == original.sets { updated.exercises[index].sets = target.sets }
            if lift.low == original.low && lift.high == original.high {
                updated.exercises[index].low = target.reps.lowerBound
                updated.exercises[index].high = target.reps.upperBound
            }
        }
        return updated
    }

    private static func samePrescription(_ lhs: Exercise, _ rhs: Exercise) -> Bool {
        lhs.name == rhs.name && lhs.sets == rhs.sets && lhs.low == rhs.low && lhs.high == rhs.high
            && lhs.category == rhs.category && lhs.restSeconds == rhs.restSeconds && lhs.perLeg == rhs.perLeg
            && lhs.muscles == rhs.muscles && lhs.aliases == rhs.aliases
    }

    package static let optionalCore: [Exercise] = [
        Exercise("Cable Crunch", 2, 10, 15),
        Exercise("Hanging Knee Raise", 2, 8, 12)
    ].enumerated().map { index, lift in
        var lift = lift
        lift.record = seedRecord(4, index)
        lift.isOptional = true
        return lift
    }

    private static let seed: [TrainingSession] = [
        .init(id: 0, name: "Push A", focus: "Chest, triceps & side delts", symbol: "arrow.up.right", exercises: [
            .init("Flat Barbell Bench Press", 4, 6, 8, compound: true),
            .init("Incline Dumbbell Press", 3, 8, 10, compound: true),
            .init("Cable Low-to-High Fly", 2, 12, 15),
            .init("Dumbbell Lateral Raises", 2, 12, 15),
            .init("Rope Triceps Pushdown", 3, 10, 12),
            .init("Overhead Cable Triceps Extension", 2, 12, 15)
        ]),
        .init(id: 1, name: "Pull A", focus: "Lats, upper back & biceps", symbol: "arrow.down.left", exercises: [
            .init("Lat Pulldown", 4, 8, 10, compound: true),
            .init("T-Bar Row", 3, 8, 10, compound: true),
            .init("Seated Cable Row", 3, 10, 12, compound: true),
            .init("Straight-Arm Cable Pulldown", 2, 12, 15),
            .init("Barbell Curl", 2, 8, 10)
        ]),
        .init(id: 2, name: "Legs A", focus: "Quads, hamstrings, glutes & calves", symbol: "arrow.down", exercises: [
            .init("Barbell Squat", 4, 6, 8, compound: true),
            .init("Leg Press", 3, 10, 12, compound: true),
            .init("Leg Extension", 3, 12, 15),
            .init("Lying Leg Curl", 3, 10, 12),
            .init("Standing Calf Raises", 3, 10, 12),
            .init("Seated Calf Raises", 2, 12, 15)
        ]),
        .init(id: 3, name: "Arms", focus: "Biceps, triceps & forearms", symbol: "figure.strengthtraining.traditional", exercises: [
            .init("Barbell Curl", 3, 8, 10),
            .init("Preacher Curl Machine", 3, 10, 12),
            .init("Incline Dumbbell Curl", 2, 10, 12),
            .init("Hammer Curl", 2, 10, 12),
            .init("Close-Grip Bench Press", 3, 8, 10, compound: true),
            .init("Rope Triceps Pushdown", 3, 10, 12),
            .init("Overhead Cable Triceps Extension", 2, 12, 15)
        ]),
        .init(id: 4, name: "Rest", focus: "Recovery", symbol: "moon.zzz", exercises: [],
              note: "Take a day off from lifting. Light walking or stretching is fine. Prioritize sleep and recovery."),
        .init(id: 5, name: "Shoulders + Chest", focus: "Front, side & rear delts, plus chest", symbol: "arrow.up", exercises: [
            .init("Seated Dumbbell Shoulder Press", 4, 8, 10, compound: true),
            .init("Incline Dumbbell Press", 3, 10, 12, compound: true),
            .init("Dumbbell Lateral Raises", 3, 12, 15),
            .init("Cable Lateral Raises", 2, 12, 15),
            .init("Cable Chest Fly", 2, 12, 15),
            .init("Reverse Pec Deck", 2, 12, 15)
        ], note: "Cable Chest Fly replaces the incline machine press because your gym doesn’t have that machine."),
        .init(id: 6, name: "Pull B", focus: "Mid back, lats, rear delts & traps", symbol: "arrow.down.left", exercises: [
            .init("Neutral-Grip Lat Pulldown", 3, 10, 12, compound: true),
            .init("T-Bar Row", 3, 10, 12, compound: true),
            .init("Seated Cable Row", 2, 12, 15, compound: true),
            .init("Reverse Pec Deck", 3, 12, 15),
            .init("Face Pulls", 2, 12, 15),
            .init("Dumbbell Shrugs", 3, 12, 15)
        ]),
        .init(id: 7, name: "Legs B", focus: "Hamstrings, glutes, quads & calves", symbol: "arrow.down", exercises: [
            .init("Romanian Deadlift", 4, 6, 8, compound: true),
            .init("Seated Leg Curl", 3, 10, 12),
            .init("Hip Thrust", 3, 8, 10, compound: true),
            .init("Bulgarian Split Squat", 3, 8, 10, compound: true, perLeg: true),
            .init("Leg Extension", 2, 12, 15),
            .init("Standing Calf Raises", 3, 12, 15)
        ], note: "Keep the Romanian Deadlift controlled and stop a rep or two before your form breaks down.")
    ]

    private static let muscles: [String: [Muscle]] = [
        "Flat Barbell Bench Press": [.chest, .triceps, .shoulders],
        "Incline Dumbbell Press": [.chest, .shoulders, .triceps],
        "Cable Low-to-High Fly": [.chest], "Cable Chest Fly": [.chest],
        "Dumbbell Lateral Raises": [.shoulders], "Cable Lateral Raises": [.shoulders],
        "Rope Triceps Pushdown": [.triceps], "Overhead Cable Triceps Extension": [.triceps],
        "Lat Pulldown": [.back, .biceps], "Neutral-Grip Lat Pulldown": [.back, .biceps],
        "T-Bar Row": [.back, .biceps], "Seated Cable Row": [.back, .biceps],
        "Straight-Arm Cable Pulldown": [.back], "Barbell Curl": [.biceps],
        "Preacher Curl Machine": [.biceps], "Incline Dumbbell Curl": [.biceps], "Hammer Curl": [.biceps],
        "Barbell Squat": [.quads, .glutes], "Leg Press": [.quads, .glutes],
        "Leg Extension": [.quads], "Lying Leg Curl": [.hamstrings], "Seated Leg Curl": [.hamstrings],
        "Standing Calf Raises": [.calves], "Seated Calf Raises": [.calves],
        "Close-Grip Bench Press": [.triceps, .chest], "Seated Dumbbell Shoulder Press": [.shoulders, .triceps],
        "Reverse Pec Deck": [.shoulders, .back], "Face Pulls": [.shoulders, .back], "Dumbbell Shrugs": [.back],
        "Romanian Deadlift": [.hamstrings, .glutes], "Hip Thrust": [.glutes],
        "Bulgarian Split Squat": [.quads, .glutes]
    ]

    package static let alternatives: [Exercise] = [
        .init("Dumbbell Bench Press", 3, 8, 12, compound: true, muscles: [.chest, .triceps]),
        .init("Machine Chest Press", 3, 8, 12, compound: true, muscles: [.chest, .triceps]),
        .init("Pec Deck", 3, 12, 15, muscles: [.chest]),
        .init("Chest-Supported Dumbbell Row", 3, 8, 12, compound: true, muscles: [.back, .biceps]),
        .init("Pull-Up", 3, 6, 10, compound: true, muscles: [.back, .biceps]),
        .init("Hack Squat", 3, 8, 12, compound: true, muscles: [.quads, .glutes]),
        .init("Dumbbell Romanian Deadlift", 3, 8, 12, compound: true, muscles: [.hamstrings, .glutes]),
        .init("Machine Shoulder Press", 3, 8, 12, compound: true, muscles: [.shoulders, .triceps])
    ] + sessions.flatMap(\.exercises)


    package static let guide = [
        ("Cycle rules", "Follow the next step on open days. Planned rest passes automatically. A missed workout or extra recovery day holds your place. Set your gym closure days in the program editor."),
        ("Warm-up", "Walk or cycle lightly for 5–10 minutes. Do 2–4 progressively heavier warm-up sets before the first heavy compound lift. Log warm-up sets separately from working sets."),
        ("Between sets", "Rest 2–3 minutes for compound lifts and 60–90 seconds for isolation lifts. The timer starts at 2:30 or 1:15, respectively. Take more time on heavy sets if you need it to maintain performance."),
        ("Reps in reserve", "Finish most working sets with 1–3 good repetitions left."),
        ("Progressive overload", "Build reps at the same weight. Once every prescribed set reaches the top of its range with good technique, use the smallest practical weight increase and build your reps again."),
        ("Recovery", "Aim for 7–9 hours of sleep, adequate protein and hydration. If gradual fat loss is also a goal, keep the calorie deficit moderate. Take a lighter week when fatigue, soreness or performance calls for it. A 6–8 week interval is a starting point."),
        ("Optional core", "After a workout, add Cable Crunch (2 × 10–15), Hanging Knee Raise (2 × 8–12), or both. Aim for up to two sessions per cycle and skip them when recovery takes priority."),
        ("Review your progress", "Log weights, reps, energy and soreness. Review the trend after 4–6 weeks. If fatigue builds or performance drops, add recovery before adding training. Stop an exercise if pain is sharp, worsening or changes how you move.")
    ]
}
