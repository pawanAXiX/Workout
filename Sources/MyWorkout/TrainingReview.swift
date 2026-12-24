import Foundation
import WorkoutCore

extension Program {
    // New program, step and placement IDs on every creation. Exercise identities
    // still resolve through the shared catalog when the draft is saved.
    static func doubleProgressionPlan() -> Program {
        func rest() -> TrainingSession {
            .init(name: "Rest", focus: "Recovery", symbol: "moon.zzz", exercises: [], isRest: true)
        }
        var plan = Program(name: "Push, pull, legs · Double progression", steps: [
            .init(name: "Push A", focus: "Chest, shoulders and triceps", exercises: [
                .init("Flat Barbell Bench Press", 4, 6, 8, compound: true),
                .init("Incline Dumbbell Press", 3, 8, 10, compound: true),
                .init("Cable Low-to-High Fly", 2, 12, 15),
                .init("Dumbbell Lateral Raises", 2, 12, 15),
                .init("Rope Triceps Pushdown", 3, 10, 12)
            ]),
            .init(name: "Pull A", focus: "Back, rear delts and biceps", exercises: [
                .init("Lat Pulldown", 3, 8, 10, compound: true),
                .init("T-Bar Row", 3, 8, 10, compound: true),
                .init("Seated Cable Row", 2, 10, 12, compound: true),
                .init("Face Pulls", 2, 12, 15),
                .init("Barbell Curl", 3, 8, 10)
            ]),
            .init(name: "Legs A", focus: "Quads and calves", exercises: [
                .init("Barbell Squat", 3, 6, 8, compound: true),
                .init("Leg Press", 3, 10, 12, compound: true),
                .init("Leg Extension", 2, 12, 15),
                .init("Lying Leg Curl", 3, 10, 12),
                .init("Standing Calf Raises", 3, 10, 12)
            ]),
            rest(),
            .init(name: "Push B", focus: "Shoulders, upper chest and triceps", exercises: [
                .init("Seated Dumbbell Shoulder Press", 3, 8, 10, compound: true),
                .init("Incline Dumbbell Press", 3, 10, 12, compound: true),
                .init("Cable Chest Fly", 2, 12, 15),
                .init("Cable Lateral Raises", 2, 12, 15),
                .init("Overhead Cable Triceps Extension", 3, 12, 15)
            ]),
            .init(name: "Pull B", focus: "Back, rear delts and biceps", exercises: [
                .init("Neutral-Grip Lat Pulldown", 3, 10, 12, compound: true),
                .init("Barbell Row", 3, 8, 10, compound: true, muscles: [.back, .biceps]),
                .init("Seated Cable Row", 2, 12, 15, compound: true),
                .init("Reverse Pec Deck", 2, 12, 15),
                .init("Hammer Curl", 3, 10, 12)
            ]),
            .init(name: "Legs B", focus: "Hamstrings and glutes", exercises: [
                .init("Romanian Deadlift", 3, 8, 10, compound: true),
                .init("Bulgarian Split Squat", 3, 8, 10, compound: true, perLeg: true),
                .init("Hip Thrust", 3, 8, 10, compound: true),
                .init("Seated Leg Curl", 3, 10, 12),
                .init("Standing Calf Raises", 3, 12, 15)
            ]),
            rest()
        ])
        plan.closedDays = []
        plan.skipRestAfterClosedDay = false
        return plan
    }
}

struct WeightReview {
    let average: Double?
    let days: Int
    let changePercent: Double?
    let twoWeeksFlat: Bool

    init(_ metrics: [BodyMetric], today: Date = .now, calendar: Calendar = .current) {
        let end = calendar.startOfDay(for: today)
        var readings: [Int: BodyMetric] = [:]
        for metric in metrics where !metric.record.isDeleted && metric.kind == .weight {
            let day = calendar.startOfDay(for: metric.date)
            guard let age = calendar.dateComponents([.day], from: day, to: end).day,
                  (0..<21).contains(age) else { continue }
            if let prior = readings[age], prior.record.updatedAt > metric.record.updatedAt { continue }
            readings[age] = metric
        }
        let weeks = (0..<3).map { week in
            (0..<7).compactMap { readings[week * 7 + $0]?.value }
        }
        func mean(_ values: [Double]) -> Double? {
            guard values.count >= 3 else { return nil }
            return values.reduce(0, +) / Double(values.count)
        }
        days = weeks[0].count
        average = mean(weeks[0])
        if let current = average, let previous = mean(weeks[1]), previous > 0 {
            changePercent = (current / previous - 1) * 100
            twoWeeksFlat = current <= previous && (mean(weeks[2]).map { previous <= $0 } ?? false)
        } else {
            changePercent = nil
            twoWeeksFlat = false
        }
    }
}
