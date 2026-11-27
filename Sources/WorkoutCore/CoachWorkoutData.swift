import Foundation

package struct WorkoutSelection {
    let workoutKeys: Set<String>
    let liftKeys: Set<String>
    let exerciseKeys: Set<String>
    var isEmpty: Bool { workoutKeys.isEmpty && liftKeys.isEmpty }

    static func resolve(in log: TrainingLog, workouts: [String], lifts: [String], program: Program? = nil) throws -> WorkoutSelection {
        guard workouts.count <= 60, lifts.count <= 100 else { throw FileFormatError.message("Choose fewer workouts or exercises at a time.") }
        let programs = program.map { [$0] } ?? log.programs.filter { !$0.record.isDeleted }
        let histories = log.visibleHistory + log.unfinishedWorkouts
        let sessionPool = programs.flatMap(\.steps) + histories.filter { program == nil || $0.programID == program?.id }.map(\.session)
        let sessions = sessionPool.filter { session in
            workouts.contains { session.id.uuidString.caseInsensitiveCompare($0) == .orderedSame || Exercise.key(session.name) == Exercise.key($0) }
        }
        let workoutKeys = Set(sessions.map { Exercise.key($0.name) })
        func nameKey(_ lift: Exercise) -> String { Exercise.key(log.definition(matching: lift.exerciseID.uuidString)?.name ?? lift.name) }
        let available = program == nil ? log.availableExercises + sessionPool.flatMap(\.exercises) : sessionPool.flatMap(\.exercises)
        func resolveLift(_ selector: String) -> Exercise? {
            let id = log.definition(matching: selector)?.id
            return available.first { $0.matchesIdentity(selector) || (id != nil && $0.exerciseID == id) }
        }
        let liftKeys = Set(lifts.compactMap(resolveLift).map(nameKey))
        let unknownWorkouts = workouts.filter { wanted in !sessions.contains { $0.id.uuidString.caseInsensitiveCompare(wanted) == .orderedSame || Exercise.key($0.name) == Exercise.key(wanted) } }
        let unknownLifts = lifts.filter { resolveLift($0) == nil }
        let unknown = unknownWorkouts + unknownLifts
        guard unknown.isEmpty else {
            throw FileFormatError.message("Couldn’t find: " + unknown.prefix(5).joined(separator: ", ") + ". Use saved workout or exercise names.")
        }
        return .init(workoutKeys: workoutKeys, liftKeys: liftKeys,
                     exerciseKeys: liftKeys.union(sessions.flatMap(\.exercises).map(nameKey)))
    }
}

package enum CoachWorkoutData {
    package static func read(action: CoachAction, log: TrainingLog) throws -> String {
        let position = action.position ?? 1
        guard (1...1000000).contains(position) else { throw FileFormatError.message("Use a set page position of 1 or greater.") }
        let offset = position - 1
        let setLimit = action.entryID != nil || action.position != nil ? 60 : 20
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        guard privacy.program || privacy.workouts else {
            throw FileFormatError.message("Workout and program sharing are both off in Coach settings.")
        }
        let programs = log.programs.filter { !$0.record.isDeleted }
        let program: Program?
        if action.program != nil {
            guard privacy.program else { throw FileFormatError.message("Program sharing is off in Coach settings.") }
            program = try action.selectedProgram(in: log)
        } else { program = nil }
        // Resolve only names that the current sharing preferences permit.
        var visible = log
        if !privacy.workouts { visible.history = []; visible.active = nil }
        if !privacy.program { visible.programs = [] }
        let selection = try WorkoutSelection.resolve(in: visible, workouts: action.workouts ?? [], lifts: action.exercises ?? [],
                                                     program: privacy.program ? program : nil)
        func date(_ value: String?) throws -> String? {
            guard let value else { return nil }
            guard DayKey.date(from: value) != nil else { throw FileFormatError.message("Use a valid YYYY-MM-DD date.") }
            return value
        }
        let start = try date(action.day ?? action.fromDay)
        let end = try date(action.day ?? action.toDay)
        if let start, let end, start > end { throw FileFormatError.message("The date range is reversed.") }

        func selectedExercises(_ session: TrainingSession) -> [Exercise] {
            if selection.liftKeys.isEmpty { return session.exercises }
            return session.exercises.filter {
                let name = log.definition(matching: $0.exerciseID.uuidString)?.name ?? $0.name
                return selection.liftKeys.contains(Exercise.key(name)) || selection.liftKeys.contains(Exercise.key($0.name))
            }
        }
        func includes(_ session: TrainingSession) -> Bool {
            (selection.workoutKeys.isEmpty || selection.workoutKeys.contains(Exercise.key(session.name)))
                && (selection.liftKeys.isEmpty || !selectedExercises(session).isEmpty)
        }
        func plan(_ session: TrainingSession) -> ContextValue {
            .object(["workout": .string(session.name), "stepID": .string(session.id.uuidString), "focus": .string(session.focus),
                     "loggingDefaults":CoachAppState.value(session.setDefaults), "recoveryDefaults":CoachAppState.value(session.recoveryDefaults),
                     "restStep": .bool(session.isRest), "variant": .string(session.variant.rawValue),
                     "note": session.note.map(ContextValue.string) ?? .null,
                     "exercises": .array(selectedExercises(session).prefix(20).map {
                      .object(["note":$0.note.map(ContextValue.string) ?? .null,"automaticRest":.bool($0.automaticRest != false),"name": .string($0.name), "exerciseID": .string($0.exerciseID.uuidString), "placementID": .string($0.id), "supersetID": $0.supersetID.map { .string($0.uuidString) } ?? .null, "slug": .string($0.slug), "sets": .number(Double($0.sets)),
                               "category": .string($0.category.rawValue), "perLeg": .bool($0.perLeg),
                               "muscles": .array($0.muscles.map { .string($0.rawValue) }),
                               "loggingDefaults":CoachAppState.value($0.setDefaults),
                               "recommendedReps": .number(Double($0.repRecommendation)), "minimumReps": .number(Double($0.low)), "maximumReps": .number(Double($0.high)),
                               "restSeconds": .number(Double($0.restSeconds))])
                     })])
        }
        func logged(_ item: WorkoutEntry) -> ContextValue {
            .object(["id": .string(item.id.uuidString), "status":.string(item.completed != nil ? "completed" : (item.id == log.active?.id ? "active" : "paused")), "day": .string(DayKey.string(from: item.started)), "workout": .string(item.session.name), "deload": .bool(item.isDeload),
                     "exercises": .array(selectedExercises(item.session).prefix(action.entryID == nil ? 20 : 40).map { lift in
                        .object(["name": .string(lift.name), "exerciseID": .string(lift.exerciseID.uuidString), "placementID": .string(lift.id), "supersetID": lift.supersetID.map { .string($0.uuidString) } ?? .null,
                                 "partnerPlacementID": item.supersetPartner(for: lift).map { .string($0.id) } ?? .null, "matchingSets": .number(Double(item.visibleSets(for: lift).count)),
                                 "nextSetPosition": offset + setLimit < item.visibleSets(for: lift).count ? .number(Double(offset + setLimit + 1)) : .null,
                                 "sets": .array(item.visibleSets(for: lift).dropFirst(offset).prefix(setLimit).map {
                            .object(["setID": .string($0.id.uuidString), "goodForm": .bool($0.goodForm), "reps": .number(Double($0.reps)), "kg": $0.weight.map(ContextValue.number) ?? .null,
                                     "rirIsEstimated": .bool($0.recommendedReps != nil),
                                     "recommendedReps": $0.recommendedReps.map { .number(Double($0)) } ?? .null,
                                     "rir": $0.rir.map { .number(Double($0)) } ?? .null, "warmup": .bool($0.isWarmup)])
                        })])
                     })])
        }

        var result: [String: ContextValue] = [:]
        if privacy.program {
            let applicable = program.map { [$0] } ?? (selection.isEmpty ? [log.program] : programs)
            var limit = 24
            var entries: [ContextValue] = []
            for item in applicable {
                let steps = item.steps.filter(includes).prefix(limit)
                if !steps.isEmpty {
                    entries.append(.object([
                        "program": .string(item.name), "programID": .string(item.id.uuidString),
                        "closedDays": .array(item.closedDays.sorted().map { .number(Double($0)) }),
                        "deloadEveryWeeks": .number(Double(item.deloadEveryWeeks)),
                        "skipRestAfterClosedDay": .bool(item.skipRestAfterClosedDay),
                        "workouts": .array(steps.map(plan))
                    ]))
                }
                limit -= steps.count
                if limit == 0 { break }
            }
            result["plans"] = .array(entries)
        }
        if privacy.workouts {
            let entries = log.visibleHistory.filter { entry in
                let day = DayKey.string(from: entry.started)
                return (action.entryID.map { $0 == entry.id } ?? true) && (start.map { day >= $0 } ?? true) && (end.map { day <= $0 } ?? true)
                    && (program.map { entry.programID == $0.id } ?? true) && includes(entry.session)
            }.sorted { $0.started > $1.started }
            result["matchingLoggedSessions"] = .number(Double(entries.count))
            result["latestSessions"] = .array(entries.prefix(10).map(logged))
            result["unfinishedSessions"] = .array(log.unfinishedWorkouts.filter { entry in
                let day = DayKey.string(from:entry.started)
                return (action.entryID.map { $0 == entry.id } ?? true) && (start.map { day >= $0 } ?? true) && (end.map { day <= $0 } ?? true)
                    && (program.map { entry.programID == $0.id } ?? true) && includes(entry.session)
            }.prefix(20).map(logged))
        }
        let bytes = try JSONEncoder().encode(result)
        guard bytes.count <= 85_000 else { throw FileFormatError.message("Choose a smaller workout or date range.") }
        return String(decoding: bytes, as: UTF8.self)
    }
}
