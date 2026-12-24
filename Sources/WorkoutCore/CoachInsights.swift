import Foundation

package enum CoachInsight: String, Codable, CaseIterable, Sendable {
    case muscleWorkload, workoutVolume, weeklyVolume, liftProgress, trainingConsistency, muscleCoverage, personalRecords, nutritionTrend

    package var title: String {
        switch self {
        case .workoutVolume, .weeklyVolume: "Training volume"
        case .liftProgress: "Lift progress"
        case .trainingConsistency: "Training consistency"
        case .muscleWorkload: "Muscle workload"
        case .muscleCoverage: "Muscle coverage"
        case .personalRecords: "Personal records"
        case .nutritionTrend: "Nutrition trends"
        }
    }
}

package enum CoachStrengthMetric: String, Codable, CaseIterable, Sendable {
    case estimatedMax, topWeight
}

package enum CoachInsights {
    package static func selectedLift(_ name: String?, log: TrainingLog) throws -> String? {
        try selectedOption(name, log: log)?.name
    }

    package static func selectedOption(_ selector: String?, log: TrainingLog) throws -> InsightsCalculator.LiftOption? {
        let options = InsightsCalculator.liftOptions(log.visibleHistory, definitions: log.exerciseDefinitions ?? [])
        guard let selector else { return options.first }
        let identity = UUID(uuidString: selector) ?? log.definition(matching: selector)?.id
        let matches = options.filter { option in
            if let identity { return option.id == identity }
            return Exercise.key(option.name) == Exercise.key(selector)
        }
        guard matches.count == 1 else { throw FileFormatError.message("Choose one exercise with logged sets.") }
        return matches.first
    }

    static func read(_ action: CoachAction, log: TrainingLog, now: Date = .now,
                     calendar: Calendar = .current) throws -> String {
        guard let insight = action.insight else { throw FileFormatError.message("Choose an Insights chart.") }
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        let filter = try CoachDateFilter(action, calendar: calendar)
        func day(_ date: Date) -> String { DayKey.string(from: date, calendar: calendar) }
        var result: [String: ContextValue] = ["insight": .string(insight.rawValue)]
        if insight == .muscleWorkload {
            guard privacy.workouts else { throw FileFormatError.message("Workout sharing is off in Coach settings.") }
            let end = try action.workloadEnd(now: now, calendar: calendar)
            let summary = RollingTrainingSummary(log: log, date: end, calendar: calendar)
            result["fromDay"] = .string(day(summary.start))
            result["throughDay"] = .string(day(end))
            result["workouts"] = .number(Double(summary.workouts))
            result["workingSets"] = .number(Double(summary.workingSets))
            result["previousWorkingSets"] = .number(Double(summary.previousWorkingSets))
            result["volumeKg"] = .number(summary.volumeKg)
            result["muscles"] = .array(summary.muscles.map {
                .object(["muscle": .string($0.muscle.rawValue), "sets": .number(Double($0.sets)),
                         "previousSets": .number(Double($0.previousSets))])
            })
            result["note"] = .string("Seven local calendar dates across programs. Warm-ups, drafts, deleted and future workouts are excluded. Sets can train several muscles; volume does not establish growth or recovery.")
        } else if insight == .nutritionTrend {
            guard privacy.nutrition else { throw FileFormatError.message("Nutrition sharing is off in Coach settings.") }
            let end = filter.end.flatMap { DayKey.date(from: $0, calendar: calendar) } ?? now
            result["points"] = .array(InsightsCalculator.nutritionTrend(log.nutritionEntries ?? [], endingOn: end, calendar: calendar)
                .filter { point in filter.start.map { $0 <= point.totals.dayKey } ?? true }.map {
                    .object(["day": .string($0.totals.dayKey), "kcal": .number($0.totals.kcal), "includesDefaultFilledValues":.bool($0.totals.includesDefaults),
                             "sevenDayAverageKcal": .number($0.averageKcal), "averageIncludesDefaultFilledValues":.bool($0.averageIncludesDefaults)])
                })
        } else if insight == .muscleCoverage {
            guard privacy.program || privacy.workouts else { throw FileFormatError.message("Workout and program sharing are off in Coach settings.") }
            func rows(_ data: [MuscleTraining]) -> ContextValue {
                .array(data.map { .object(["muscle": .string($0.muscle.rawValue), "sets": .number(Double($0.sets)),
                                           "sessions": .number(Double($0.sessions))]) })
            }
            if privacy.program { result["plannedPerCycle"] = rows(log.muscleTraining(actual: false)) }
            if privacy.workouts {
                var scoped = log
                scoped.history = log.visibleHistory.filter { filter.includes(day($0.started)) }
                result["loggedThisCycle"] = rows(scoped.muscleTraining(actual: true))
            }
        } else {
            guard privacy.workouts else { throw FileFormatError.message("Workout sharing is off in Coach settings.") }
            let entries = log.visibleHistory.filter { filter.includes(day($0.started)) }
            switch insight {
            case .workoutVolume:
                result["points"] = .array(InsightsCalculator.volumePerWorkout(entries).suffix(20).map {
                    .object(["day": .string(day($0.date)), "workoutID": .string($0.id.uuidString),
                             "volumeKg": .number($0.kg), "bodyweightSets": .number(Double($0.bodyweightSets)), "deload": .bool($0.isDeload)])
                })
            case .weeklyVolume, .trainingConsistency:
                result["weeks"] = .array(InsightsCalculator.volumePerWeek(entries, calendar: calendar).suffix(12).map {
                    .object(["weekStarting": .string(day($0.date)), "volumeKg": .number($0.kg),
                             "completedWorkouts": .number(Double($0.sessions)), "deloadSessions": .number(Double($0.deloadSessions))])
                })
                if insight == .trainingConsistency, privacy.program {
                    result["projectedWorkoutsNextSevenDays"] = .number(Double(InsightsCalculator.projectedWeeklySessions(log, from: now, calendar: calendar)))
                }
            case .liftProgress:
                let lift = try selectedOption(action.exercise, log: log)
                if let lift {
                    result["exercise"] = .string(lift.name)
                    result["exerciseID"] = .string(lift.id.uuidString)
                }
                let metric = action.strengthMetric ?? .estimatedMax
                result["metric"] = .string(metric.rawValue)
                let points = lift.map { InsightsCalculator.exerciseProgress(entries, exerciseName: $0.name, exerciseID: $0.id) } ?? []
                result["points"] = .array(points.suffix(60).map {
                    .object(["day": .string(day($0.date)), "workoutID": .string($0.id.uuidString),
                             "kg": .number(metric == .topWeight ? $0.topWeight : $0.estimatedMax)])
                })
            case .personalRecords:
                var scoped = log
                scoped.history = entries
                let key = try action.exercise.flatMap { try selectedOption($0, log: log)?.id }
                result["records"] = .array(scoped.records().filter { key == nil || $0.exerciseID == key }.prefix(60).map {
                    .object(["exerciseID": .string($0.exerciseID.uuidString), "exercise": .string($0.exercise), "day": .string(day($0.date)),
                             "estimatedMaxKg": .number($0.estimatedMax), "reps": .number(Double($0.set.reps)),
                             "weightKg": $0.set.weight.map(ContextValue.number) ?? .null])
                })
            case .muscleWorkload, .muscleCoverage, .nutritionTrend:
                break
            }
        }
        return String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
    }
}


extension CoachAction {
    package static func workloadEndDate(day: Date?, now: Date = .now, calendar: Calendar = .current) throws -> Date {
        try CoachAction(kind: .getInsights, day: day.map { DayKey.string(from: $0, calendar: calendar) }).workloadEnd(now: now, calendar: calendar)
    }
    package func workloadEnd(now: Date = .now, calendar: Calendar = .current) throws -> Date {
        guard fromDay == nil else { throw FileFormatError.message("Muscle workload has a fixed seven-day window. Choose day or toDay for its end.") }
        guard day == nil || toDay == nil || day == toDay else { throw FileFormatError.message("Choose one end date for muscle workload.") }
        guard let key = day ?? toDay else { return now }
        guard let date = DayKey.date(from: key, calendar: calendar), date <= now,
              let next = calendar.date(byAdding: .day, value: 1, to: date) else {
            throw FileFormatError.message("Choose a workload date up to today.")
        }
        return min(now, next.addingTimeInterval(-0.001))
    }
}
