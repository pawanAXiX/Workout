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
        let exercisePosition = action.exercisePosition ?? 1
        let pageModes = [action.historyOffset, action.planOffset, action.unfinishedOffset].compactMap { $0 }
        guard pageModes.count <= 1, pageModes.allSatisfy({ $0 >= 0 }) else {
            throw FileFormatError.message("Use one nonnegative page offset at a time.")
        }
        guard (1...1000000).contains(exercisePosition), action.exercisePosition == nil || action.entryID != nil || (action.planOffset != nil && action.workouts?.count == 1) else {
            throw FileFormatError.message("Use an exercise position with an exact workout entryID, or a plan page filtered to one workout.")
        }
        let exerciseOffset = exercisePosition - 1
        var setLimit = action.entryID != nil || action.position != nil ? 60 : 20
        var exerciseLimit = action.exercisePosition != nil ? 1 : (action.entryID == nil ? 20 : 40)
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
                     "matchingExercises": .number(Double(selectedExercises(session).count)),
                     "exercisesTruncated": .bool(exerciseOffset + exerciseLimit < selectedExercises(session).count),
                     "nextExercisePosition": exerciseOffset + exerciseLimit < selectedExercises(session).count ? .number(Double(exerciseOffset + exerciseLimit + 1)) : .null,
                     "loggingDefaults":CoachAppState.value(session.setDefaults), "recoveryDefaults":CoachAppState.value(session.recoveryDefaults),
                     "restStep": .bool(session.isRest), "variant": .string(session.variant.rawValue),
                     "note": session.note.map(ContextValue.string) ?? .null,
                     "exercises": .array(selectedExercises(session).dropFirst(exerciseOffset).prefix(exerciseLimit).map {
                      .object(["note":$0.note.map(ContextValue.string) ?? .null,"automaticRest":.bool($0.automaticRest != false),"weightIncrementKg": .number($0.weightIncrementKg),"name": .string($0.name), "exerciseID": .string($0.exerciseID.uuidString), "placementID": .string($0.id), "supersetID": $0.supersetID.map { .string($0.uuidString) } ?? .null, "slug": .string($0.slug), "sets": .number(Double($0.sets)),
                               "category": .string($0.category.rawValue), "perLeg": .bool($0.perLeg),
                               "muscles": .array($0.muscles.map { .string($0.rawValue) }),
                               "loggingDefaults":CoachAppState.value($0.setDefaults),
                               "recommendedReps": .number(Double($0.repRecommendation)), "minimumReps": .number(Double($0.low)), "maximumReps": .number(Double($0.high)),
                               "restSeconds": .number(Double($0.restSeconds))])
                     })])
        }
        func logged(_ item: WorkoutEntry) -> ContextValue {
            let exercises = selectedExercises(item.session)
            return .object(["id": .string(item.id.uuidString), "status":.string(item.completed != nil ? "completed" : (item.id == log.active?.id ? "active" : "paused")), "day": .string(DayKey.string(from: item.started)), "workout": .string(item.session.name), "deload": .bool(item.isDeload),
                     "matchingExercises": .number(Double(exercises.count)),
                     "nextExercisePosition": exerciseOffset + exerciseLimit < exercises.count ? .number(Double(exerciseOffset + exerciseLimit + 1)) : .null,
                     "exercises": .array(exercises.dropFirst(exerciseOffset).prefix(exerciseLimit).map { lift in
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

        if let planOffset = action.planOffset {
            guard privacy.program else { throw FileFormatError.message("Program sharing is off in Coach settings.") }
            let applicable = program.map { [$0] } ?? (selection.isEmpty ? [log.program] : programs)
            let items = applicable.flatMap { item in item.steps.filter(includes).map { (item, $0) } }
            let remaining = Array(items.dropFirst(planOffset))
            var pageCount = min(24, remaining.count)
            while true {
                let page = Array(remaining.prefix(pageCount))
                let grouped = applicable.compactMap { item -> ContextValue? in
                    let steps = page.filter { $0.0.id == item.id }.map { plan($0.1) }
                    guard !steps.isEmpty else { return nil }
                    return .object(["program": .string(item.name), "programID": .string(item.id.uuidString),
                                    "closedDays": .array(item.closedDays.sorted().map { .number(Double($0)) }),
                                    "deloadEveryWeeks": .number(Double(item.deloadEveryWeeks)),
                                    "skipRestAfterClosedDay": .bool(item.skipRestAfterClosedDay), "workouts": .array(steps)])
                }
                let next = planOffset + page.count
                let result: [String: ContextValue] = ["plans": .array(grouped), "matchingPlanWorkouts": .number(Double(items.count)),
                    "nextPlanOffset": next < items.count ? .number(Double(next)) : .null, "planPageOnly": .bool(true)]
                let encoded = try JSONEncoder().encode(result)
                if encoded.count <= 85_000 { return String(decoding: encoded, as: UTF8.self) }
                if pageCount > 1 { pageCount = max(1, pageCount / 2); continue }
                if exerciseLimit > 1 { exerciseLimit = max(1, exerciseLimit / 2); continue }
                throw FileFormatError.message("This plan is too large to return. Select one workout and exercise.")
            }
        }

        if let unfinishedOffset = action.unfinishedOffset {
            guard privacy.workouts else { throw FileFormatError.message("Workout sharing is off in Coach settings.") }
            let items = log.unfinishedWorkouts.filter { entry in
                let day = DayKey.string(from: entry.started)
                return (action.entryID.map { $0 == entry.id } ?? true) && (start.map { day >= $0 } ?? true) && (end.map { day <= $0 } ?? true)
                    && (program.map { entry.programID == $0.id } ?? true) && includes(entry.session)
            }
            let remaining = Array(items.dropFirst(unfinishedOffset))
            var pageCount = min(20, remaining.count)
            while true {
                let page = Array(remaining.prefix(pageCount))
                let next = unfinishedOffset + page.count
                let result: [String: ContextValue] = ["unfinishedSessions": .array(page.map(logged)),
                    "matchingUnfinishedSessions": .number(Double(items.count)),
                    "nextUnfinishedOffset": next < items.count ? .number(Double(next)) : .null, "unfinishedPageOnly": .bool(true)]
                let encoded = try JSONEncoder().encode(result)
                if encoded.count <= 85_000 { return String(decoding: encoded, as: UTF8.self) }
                if pageCount > 1 { pageCount = max(1, pageCount / 2); continue }
                if exerciseLimit > 1 { exerciseLimit = max(1, exerciseLimit / 2); continue }
                if setLimit > 1 { setLimit = max(1, setLimit / 2); continue }
                throw FileFormatError.message("This unfinished workout is too large. Select one workout entry and exercise.")
            }
        }

        var result: [String: ContextValue] = [:]
        let historyOnlyPage = action.historyOffset != nil
        if privacy.program && !historyOnlyPage {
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
            result["plansTruncated"] = .bool(limit == 0)
        }
        if privacy.workouts {
            let entries = log.visibleHistory.filter { entry in
                let day = DayKey.string(from: entry.started)
                return (action.entryID.map { $0 == entry.id } ?? true) && (start.map { day >= $0 } ?? true) && (end.map { day <= $0 } ?? true)
                    && (program.map { entry.programID == $0.id } ?? true) && includes(entry.session)
            }.sorted { $0.started > $1.started }
            result["matchingLoggedSessions"] = .number(Double(entries.count))
            let historyOffset = action.historyOffset ?? 0
            guard historyOffset >= 0 else { throw FileFormatError.message("Use a history offset of 0 or greater.") }
            let remaining = Array(entries.dropFirst(historyOffset))
            var pageCount = min(10, remaining.count)
            var encodedSize = 0
            let unfinished = historyOnlyPage ? [] : log.unfinishedWorkouts.filter { entry in
                let day = DayKey.string(from: entry.started)
                return (action.entryID.map { $0 == entry.id } ?? true) && (start.map { day >= $0 } ?? true) && (end.map { day <= $0 } ?? true)
                    && (program.map { entry.programID == $0.id } ?? true) && includes(entry.session)
            }
            while true {
                let page = Array(remaining.prefix(pageCount))
                result["latestSessions"] = .array(page.map(logged))
                let nextOffset = historyOffset + page.count
                result["nextHistoryOffset"] = nextOffset < entries.count ? .number(Double(nextOffset)) : .null
                if !historyOnlyPage {
                    result["unfinishedSessions"] = .array(unfinished.prefix(20).map(logged))
                    result["matchingUnfinishedSessions"] = .number(Double(unfinished.count))
                    result["unfinishedTruncated"] = .bool(unfinished.count > 20)
                }
                encodedSize = try JSONEncoder().encode(result).count
                // Leave room for the metadata appended after the paging loop.
                if encodedSize <= 84_800 { break }
                if pageCount > 1 { pageCount = max(1, pageCount / 2); continue }
                if result["plans"] != nil {
                    result.removeValue(forKey: "plans")
                    result["plansOmittedForSize"] = .bool(true)
                    continue
                }
                if exerciseLimit > 1 { exerciseLimit = max(1, exerciseLimit / 2); continue }
                if setLimit > 1 { setLimit = max(1, setLimit / 2); continue }
                throw FileFormatError.message("This response is too large. Select one workout entry and exercise, or inspect Workout History.")
            }
            result["historyPageOnly"] = .bool(historyOnlyPage)
        }
        let bytes = try JSONEncoder().encode(result)
        guard bytes.count <= 85_000 else { throw FileFormatError.message("Choose a smaller workout or date range.") }
        return String(decoding: bytes, as: UTF8.self)
    }
}
