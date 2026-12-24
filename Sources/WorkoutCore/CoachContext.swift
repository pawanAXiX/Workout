import Foundation

package enum ContextValue: Codable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: ContextValue]), array([ContextValue]), null

    package init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let flag = try? value.decode(Bool.self) { self = .bool(flag) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let string = try? value.decode(String.self) { self = .string(string) }
        else if let array = try? value.decode([ContextValue].self) { self = .array(array) }
        else { self = .object(try value.decode([String: ContextValue].self)) }
    }

    package func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case let .string(string): try value.encode(string)
        case let .number(number): try value.encode(number)
        case let .bool(flag): try value.encode(flag)
        case let .object(object): try value.encode(object)
        case let .array(array): try value.encode(array)
        case .null: try value.encodeNil()
        }
    }
}

package struct CoachLoggerTarget: Sendable {
    package let workoutID: UUID
    package let exerciseID: String

    package init(workoutID: UUID, exerciseID: String) {
        self.workoutID = workoutID
        self.exerciseID = exerciseID
    }
}

package enum CoachContextBuilder {
    package static func build(_ log: TrainingLog, today: Date = .now, programOnly: Bool = false,
                              loggerTarget: CoachLoggerTarget? = nil) throws -> String {
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        var data: [String: ContextValue] = [
            "today": .string(DayKey.string(from: today)),
            "units": .object(["weight": .string("kg"), "waist": .string("cm"), "energy": .string("kcal")])
        ]
        if privacy.program || programOnly {
            if let profile = log.settings?.trainingPreferences {
                data["trainingPreferences"] = .object(["goal":.string(profile.goal.rawValue),"experience":.string(profile.experience.rawValue),
                    "equipment":.array(profile.equipment.map { .string($0.rawValue) }),"sessionMinutes":.number(Double(profile.durationMinutes))])
            }
            if let location = log.selectedEquipmentProfile {
                data["equipmentLocation"] = .object(["name": .string(location.name),
                    "equipment": .array(location.equipment.map { .string($0.rawValue) })])
            }
            data["program"] = .object([
                "name": .string(log.program.name), "deloadIntervalWeeks": .number(Double(log.program.deloadEveryWeeks)),
                "closureDays": .array(log.program.closedDays.sorted().map { .number(Double($0)) }),
                "steps": .array(log.program.steps.enumerated().map { index, step in
                    .object(["index": .number(Double(index)), "title": .string(step.name),
                             "focus": .string(step.focus),
                             "exercises": .array(step.exercises.map(lift))])
                })
            ])
            data["cycle"] = .object([
                "currentStepIndex": .number(Double(log.nextStep)),
                "currentStepTitle": .string(log.program.steps[log.nextStep].name),
                "deloadActive": .bool(log.isDeloading(on: today))
            ])
        }
        if privacy.workouts && !programOnly {
            data["loggerSelection"] = loggerTarget.flatMap { loggerSelection($0, in: log) }
            data["recentSessions"] = .array(log.visibleHistory.filter { !$0.session.isRest }.suffix(8).map { entry in
                .object([
                    "note": entry.note.map { .string(String($0.prefix(400))) } ?? .null,
                    "date": .string(DayKey.string(from: entry.started)), "step": .string(entry.session.name),
                    "deload": .bool(entry.isDeload),
                    "energy": entry.energy.map { .number(Double($0)) } ?? .null,
                    "soreness": entry.soreness.map { .number(Double($0)) } ?? .null,
                    "exercises": .array(entry.session.exercises.map { exercise in
                        .object(["note": exercise.note.map { .string(String($0.prefix(400))) } ?? .null, "automaticRest":.bool(exercise.automaticRest != false), "weightIncrementKg": .number(exercise.weightIncrementKg),
                 "name": .string(exercise.name), "exerciseID": .string(exercise.exerciseID.uuidString),
                                 "placementID": .string(exercise.id), "supersetID": exercise.supersetID.map { .string($0.uuidString) } ?? .null, "slug": .string(exercise.slug), "extra": .bool(exercise.isExtra == true),
                                 "sets": .array(entry.visibleSets(for: exercise).map { set in
                                     .object(["reps": .number(Double(set.reps)), "kg": set.weight.map(ContextValue.number) ?? .null,
                                              "rirIsEstimated": .bool(set.recommendedReps != nil),
                                              "recommendedReps": set.recommendedReps.map { .number(Double($0)) } ?? .null,
                                              "rir": set.rir.map { .number(Double($0)) } ?? .null,
                                              "warmup": .bool(set.isWarmup), "goodForm": .bool(set.goodForm)])
                                 })])
                    })
                ])
            })
            data["weeklySummary"] = .array(InsightsCalculator.volumePerWeek(log.visibleHistory).suffix(12).map {
                .object(["weekStart": .string(DayKey.string(from: $0.date)), "sessions": .number(Double($0.sessions)),
                         "workingSets": .number(Double($0.workingSets)), "volumeKg": .number($0.kg)])
            })
            data["personalRecords"] = .array(log.records().map {
                .object(["exercise": .string($0.exercise), "e1rmKg": .number($0.estimatedMax),
                         "date": .string(DayKey.string(from: $0.date))])
            })
            let logged = log.muscleTraining(actual: true)
            data["muscleCoverage"] = .array(log.muscleTraining(actual: false).map { planned in
                let done = logged.first { $0.muscle == planned.muscle }
                return .object(["muscle": .string(planned.muscle.rawValue), "plannedSets": .number(Double(planned.sets)),
                                "loggedSets": .number(Double(done?.sets ?? 0)), "sessions": .number(Double(done?.sessions ?? 0))])
            })
        }
        if privacy.body && !programOnly {
            data["profileMeasurements"] = .object(Dictionary(uniqueKeysWithValues:BodyMetricKind.allCases.compactMap { kind in
                guard let value = log.latestMeasurement(kind) else { return nil }
                return (kind.rawValue,ContextValue.object(["value":.number(value.value),"unit":.string(kind.unit),"day":.string(DayKey.string(from:value.date))]))
            }))
            let readings = log.metrics.filter { !$0.record.isDeleted }.sorted { $0.date < $1.date }.suffix(30)
            let grouped = Dictionary(grouping: readings) { DayKey.string(from: $0.date) }
            data["bodyMetrics"] = .array(grouped.keys.sorted().map { day in
                let entries = grouped[day, default: []]
                func value(_ kind: BodyMetricKind) -> ContextValue { entries.last { $0.kind == kind }.map { .number($0.value) } ?? .null }
                return .object(["date": .string(day), "weightKg": value(.weight), "heightCm":value(.height), "waistCm": value(.waist), "bodyFatPct": value(.bodyFat)])
            })
        }
        if privacy.nutrition && !programOnly {
            data["nutrientCatalog"] = .array(log.nutrients.map { .object(["id": .string($0.id), "name": .string($0.name), "unit": .string($0.unit)]) })
            data["nutritionDefaultPolicy"] = .string("Values marked as default-filled are configured fallback totals, not observed intake. Do not infer actual dietary adherence from them.")
            let days = (0..<14).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 13, to: today) }
            data["nutrition"] = .array(InsightsCalculator.nutritionDaily(log.nutritionEntries ?? [], days: days).map {
                .object(["date": .string($0.dayKey), "kcal": .number($0.kcal), "includesDefaultFilledValues":.bool($0.includesDefaults),
                         "proteinG": $0.hasMacros ? .number($0.protein) : .null,
                         "carbsG": $0.hasMacros ? .number($0.carbs) : .null,
                         "fatG": $0.hasMacros ? .number($0.fat) : .null])
            })
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func text() throws -> String { String(decoding: try encoder.encode(data), as: UTF8.self) }
        var output = try text()
        for key in ["nutrition", "bodyMetrics", "recentSessions", "weeklySummary"] {
            let minimum = key == "recentSessions" ? 3 : 0
            while output.count > 40000 {
                guard case var .array(values) = data[key], values.count > minimum else { break }
                values.removeFirst()
                data[key] = .array(values)
                output = try text()
            }
        }
        guard output.count <= 40000 else { throw FileFormatError.message("This program is too large to send to the Coach. Shorten the program or turn off Program sharing.") }
        return output
    }

    private static func lift(_ exercise: Exercise) -> ContextValue {
        .object(["note":exercise.note.map { .string(String($0.prefix(400))) } ?? .null,"automaticRest":.bool(exercise.automaticRest != false),"weightIncrementKg": .number(exercise.weightIncrementKg),"name": .string(exercise.name), "exerciseID": .string(exercise.exerciseID.uuidString),
                                 "placementID": .string(exercise.id), "supersetID": exercise.supersetID.map { .string($0.uuidString) } ?? .null, "slug": .string(exercise.slug), "sets": .number(Double(exercise.sets)),
                 "repsMin": .number(Double(exercise.low)), "repsMax": .number(Double(exercise.high)),
                 "restSeconds": .number(Double(exercise.restSeconds)), "category": .string(exercise.category.rawValue.lowercased()),
                 "perLeg": .bool(exercise.perLeg),
                 "muscleGroups": .array(ExerciseCatalog.muscles(for: exercise).map { .string($0.rawValue) })])
    }

    private static func loggerSelection(_ target: CoachLoggerTarget, in log: TrainingLog) -> ContextValue? {
        guard let entry = log.active, entry.id == target.workoutID,
              let exercise = entry.session.exercises.first(where: { $0.id == target.exerciseID })
        else { return nil }
        let index = entry.workingSets(for: exercise).count
        let progression = log.progression(for: exercise, in: entry, deload: entry.isDeload)
        var selection: [String: ContextValue] = [
            "name": .string(exercise.name),
            "exerciseID": .string(exercise.exerciseID.uuidString),
            "placementID": .string(exercise.id)
        ]
        if progression.targets.indices.contains(index), !progression.targets[index].loadUnavailable,
           ExerciseEquipment.compatibility(exercise, profile: log.selectedEquipmentProfile) != .unavailable {
            let suggestion = progression.targets[index]
            selection["suggestedWorkingSet"] = .object([
                "number": .number(Double(index + 1)),
                "reps": .number(Double(suggestion.reps)),
                "kg": suggestion.weight.map(ContextValue.number) ?? .null,
                "reason": progression.message.map(ContextValue.string) ?? .null
            ])
        }
        return .object(selection)
    }

    package static func prompt(_ log: TrainingLog, loggerTarget: CoachLoggerTarget? = nil) throws -> String {
        let notes = (log.coachReferences ?? []).filter(\.enabled).prefix(3)
            .map { $0.title + "\n" + $0.text }.joined(separator: "\n\n")
        return [CoachPrompt.role, CoachKnowledge.text,
                notes.isEmpty ? "" : "USER REFERENCE NOTES\n" + notes,
                CoachPrompt.changeFormat, "DATA:\n" + (try build(log, loggerTarget: loggerTarget))].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
