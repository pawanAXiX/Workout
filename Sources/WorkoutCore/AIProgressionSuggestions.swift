import Foundation

package struct AISetSuggestion: Codable, Equatable, Sendable {
    package var placementID: String
    package var programID: UUID
    package var stepID: UUID
    package var exerciseID: UUID
    package var reps: Int
    package var weightKg: Double?
    package var reason: String
    package var generatedAt: Date
    package var basisWorkoutID: UUID?
    package var weightIncrementKg: Double?
    package var basisRevision: Date?
    package var targetSets: Int?
    package var targetLow: Int?
    package var targetHigh: Int?

    package init(placementID: String, programID: UUID, stepID: UUID, exerciseID: UUID, reps: Int, weightKg: Double?, reason: String, generatedAt: Date, basisWorkoutID: UUID?, weightIncrementKg: Double? = nil, basisRevision: Date? = nil, targetSets: Int? = nil, targetLow: Int? = nil, targetHigh: Int? = nil) {
        self.placementID = placementID
        self.programID = programID
        self.stepID = stepID
        self.exerciseID = exerciseID
        self.reps = reps
        self.weightKg = weightKg
        self.reason = reason
        self.generatedAt = generatedAt
        self.basisWorkoutID = basisWorkoutID
        self.weightIncrementKg = weightIncrementKg
        self.basisRevision = basisRevision
        self.targetSets = targetSets
        self.targetLow = targetLow
        self.targetHigh = targetHigh
    }

    package var isValid: Bool {
        !placementID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (1...999).contains(reps)
            && (weightKg.map { $0.isFinite && (0...10_000).contains($0) } ?? true)
            && (weightIncrementKg == nil || weightIncrementKg == 2.5 || weightIncrementKg == 5)
            && !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && reason.trimmingCharacters(in: .whitespacesAndNewlines).count <= 240
    }
}

package struct AIProgressionPreviousSet: Codable, Equatable, Sendable {
    package var reps: Int
    package var weightKg: Double?
    package var goodForm: Bool

    package init(reps: Int, weightKg: Double?, goodForm: Bool) {
        self.reps = reps
        self.weightKg = weightKg
        self.goodForm = goodForm
    }
}

package struct AIProgressionRequest: Equatable, Sendable {
    package struct PriorSession: Equatable, Sendable {
        package var workoutID: UUID
        package var date: Date
        package var sets: [AIProgressionPreviousSet]
    }

    package var programID: UUID
    package var stepID: UUID
    package var placementID: String
    package var exerciseID: UUID
    package var exerciseName: String
    package var workoutName: String
    package var sets: Int
    package var low: Int
    package var high: Int
    package var weightIncrementKg: Double
    package var basisRevision: Date?
    package var previousWorkoutID: UUID?
    package var previousDate: Date?
    package var recentSessions: [PriorSession]

    package init(programID: UUID, stepID: UUID, placementID: String, exerciseID: UUID, exerciseName: String, workoutName: String, sets: Int, low: Int, high: Int, weightIncrementKg: Double = 2.5, basisRevision: Date? = nil, previousWorkoutID: UUID?, previousDate: Date?, recentSessions: [PriorSession]) {
        self.programID = programID
        self.stepID = stepID
        self.placementID = placementID
        self.exerciseID = exerciseID
        self.exerciseName = exerciseName
        self.workoutName = workoutName
        self.sets = sets
        self.low = low
        self.high = high
        self.weightIncrementKg = weightIncrementKg
        self.basisRevision = basisRevision
        self.previousWorkoutID = previousWorkoutID
        self.previousDate = previousDate
        self.recentSessions = recentSessions
    }
}

package struct ScopedProgressionMatch: Sendable {
    package var entry: WorkoutEntry
    package var lift: Exercise
    package var workingSets: [WorkingSet]

    package init(entry: WorkoutEntry, lift: Exercise, workingSets: [WorkingSet]) {
        self.entry = entry
        self.lift = lift
        self.workingSets = workingSets
    }
}

extension TrainingLog {
    package func scopedProgressionMatches(for exercise: Exercise, programID: UUID, stepID: UUID, placementID: String, exerciseID: UUID, excluding entryID: UUID? = nil) -> [ScopedProgressionMatch] {
        guard exercise.id == placementID, exercise.exerciseID == exerciseID else { return [] }
        let cutoff = entryID.flatMap { id in history.first { $0.id == id }?.started }
        return history.compactMap { entry -> ScopedProgressionMatch? in
            guard !entry.record.isDeleted, entry.id != entryID, entry.completed != nil,
                  cutoff.map({ entry.started < $0 }) ?? true,
                  !entry.isDeload, !entry.session.isRest, !entry.session.record.isDeleted else { return nil }
            let lifts = entry.session.exercises.filter { $0.exerciseID == exerciseID && !$0.record.isDeleted }
            let exact = entry.programID == programID && entry.session.id == stepID
                ? lifts.first { $0.id == placementID } : nil
            guard let lift = exact ?? lifts.first(where: { !entry.workingSets(for: $0).isEmpty }) else { return nil }
            let sets = entry.workingSets(for: lift)
            guard !sets.isEmpty else { return nil }
            return ScopedProgressionMatch(entry: entry, lift: lift, workingSets: sets)
        }.sorted {
            if $0.entry.started == $1.entry.started { return $0.entry.id.uuidString > $1.entry.id.uuidString }
            return $0.entry.started > $1.entry.started
        }
    }
}

package enum AIProgressionSuggestions {
    package static let refreshInterval: TimeInterval = 7 * 24 * 60 * 60
    private static let clockSkewTolerance: TimeInterval = 5 * 60

    package static func requests(for log: TrainingLog, now: Date = .now) -> [AIProgressionRequest] {
        let program = log.program
        guard !program.record.isDeleted else { return [] }
        var requests: [AIProgressionRequest] = []
        for step in program.steps where !step.isRest && !step.record.isDeleted {
            for lift in step.exercises where !lift.record.isDeleted {
                if lift.suggestionReps != nil || lift.suggestionWeightKg != nil { continue }
                let matches = log.scopedProgressionMatches(for: lift, programID: program.id, stepID: step.id, placementID: lift.id, exerciseID: lift.exerciseID)
                guard let latest = matches.first else { continue }
                if hasFreshSuggestion(lift.aiSuggestion, programID: program.id, stepID: step.id, lift: lift, basisWorkoutID: latest.entry.id, basisRevision: latest.entry.record.updatedAt, now: now) { continue }
                let priorSessions = matches.prefix(3).map { match in
                    AIProgressionRequest.PriorSession(
                        workoutID: match.entry.id,
                        date: match.entry.completed ?? match.entry.started,
                        sets: match.workingSets.map { AIProgressionPreviousSet(reps: $0.reps, weightKg: $0.weight, goodForm: $0.goodForm) }
                    )
                }
                requests.append(.init(programID: program.id, stepID: step.id, placementID: lift.id, exerciseID: lift.exerciseID, exerciseName: lift.name, workoutName: step.name, sets: lift.sets, low: lift.low, high: lift.high, weightIncrementKg: lift.weightIncrementKg, basisRevision: latest.entry.record.updatedAt, previousWorkoutID: latest.entry.id, previousDate: latest.entry.completed ?? latest.entry.started, recentSessions: Array(priorSessions)))
            }
        }
        return requests
    }

    package static func systemPrompt(for requests: [AIProgressionRequest]) -> String {
        _ = requests
        return """
        You are a conservative strength training progression assistant.
        Use only the supplied workout data. Never invent sessions, sets, exercises, injuries, or equipment.
        Output ONLY a JSON object with this exact shape:
        {"suggestions":[{"placementID":"...","exerciseID":"...","reps":N,"weightKg":N_or_null,"reason":"..."}]}
        Rules:
        - Include only exact supplied placementID and exerciseID pairs.
        - One suggestion per requested placement. No duplicates.
        - reps must be an integer within that request's low...high.
        - weightKg may be null for bodyweight or no-load work.
        - Use the supplied weightIncrementKg for weight changes relative to the latest working weight. Never increase more than max(weightIncrementKg, 0.05 * latestWorkingWeight).
        - After missed reps, poor form, or non-uniform load, hold or reduce; do not increase.
        - Keep reason concise and factual.
        - No prose, markdown, or extra keys.
        """
    }

    package static func messages(for requests: [AIProgressionRequest], today: Date = .now) -> [ChatTurn] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let payload: [[String: Any]] = requests.map { request in
            [
                "programID": request.programID.uuidString,
                "stepID": request.stepID.uuidString,
                "placementID": request.placementID,
                "exerciseID": request.exerciseID.uuidString,
                "exerciseName": request.exerciseName,
                "workoutName": request.workoutName,
                "targetSets": request.sets,
                "weightIncrementKg": request.weightIncrementKg,
                "repRange": ["low": request.low, "high": request.high],
                "previousWorkoutID": request.previousWorkoutID?.uuidString as Any,
                "previousDate": request.previousDate.map(formatter.string(from:)) as Any,
                "recentSessions": request.recentSessions.map { session in
                    [
                        "workoutID": session.workoutID.uuidString,
                        "date": formatter.string(from: session.date),
                        "sets": session.sets.map { ["reps": $0.reps, "weightKg": $0.weightKg as Any, "goodForm": $0.goodForm] }
                    ]
                }
            ]
        }
        let body: [String: Any] = ["today": formatter.string(from: today), "requests": payload]
        let data = (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data("{}".utf8)
        return [.init(role: .user, text: "Suggest next working-set targets for these placements.\n" + String(decoding: data, as: UTF8.self))]
    }

    package static func parse(_ response: String, for requests: [AIProgressionRequest], now: Date = .now) -> [AISetSuggestion] {
        guard let object = jsonObject(in: response),
              let rawSuggestions = object["suggestions"] as? [[String: Any]] else { return [] }
        let requestsByKey = Dictionary(uniqueKeysWithValues: requests.map { (key(placementID: $0.placementID, exerciseID: $0.exerciseID), $0) })
        var seen: Set<String> = []
        var result: [AISetSuggestion] = []
        for raw in rawSuggestions {
            guard let placementID = raw["placementID"] as? String,
                  let exerciseIDString = raw["exerciseID"] as? String,
                  let exerciseID = UUID(uuidString: exerciseIDString),
                  let reps = intValue(raw["reps"]) else { continue }
            let requestKey = key(placementID: placementID, exerciseID: exerciseID)
            guard seen.insert(requestKey).inserted,
                  let request = requestsByKey[requestKey] else { continue }
            guard (request.low...request.high).contains(reps) else { continue }
            let weightKg = doubleValue(raw["weightKg"])
            if raw["weightKg"] != nil && !(raw["weightKg"] is NSNull) && weightKg == nil { continue }
            if let weightKg, !(weightKg.isFinite && (0...10_000).contains(weightKg)) { continue }
            let latestWeight = latestWorkingWeight(request)
            if let latestWeight, latestWeight > 0, let weightKg {
                let minimum = max(0, 0.75 * latestWeight)
                let maximum = latestWeight + max(request.weightIncrementKg, 0.05 * latestWeight) + 0.000_000_1
                guard weightKg >= minimum && weightKg <= maximum else { continue }
                if weightKg > latestWeight {
                    let sets = request.recentSessions.first?.sets ?? []
                    guard sets.count >= request.sets,
                          sets.allSatisfy({ $0.goodForm && $0.reps >= request.high && $0.weightKg == latestWeight }) else { continue }
                }
                if request.weightIncrementKg == 5 {
                    let steps = (weightKg - latestWeight) / request.weightIncrementKg
                    guard abs(steps - steps.rounded()) < 0.000_001 else { continue }
                    if weightKg > latestWeight {
                        let sets = request.recentSessions.first?.sets ?? []
                        guard sets.count >= request.sets,
                              sets.allSatisfy({ $0.goodForm && $0.reps >= request.high && $0.weightKg == latestWeight }) else { continue }
                    }
                }
            }
            let reason = trimmedReason(raw["reason"] as? String ?? "")
            guard !reason.isEmpty else { continue }
            result.append(.init(placementID: request.placementID, programID: request.programID, stepID: request.stepID, exerciseID: request.exerciseID, reps: reps, weightKg: weightKg, reason: reason, generatedAt: now, basisWorkoutID: request.previousWorkoutID, weightIncrementKg: request.weightIncrementKg, basisRevision: request.basisRevision, targetSets: request.sets, targetLow: request.low, targetHigh: request.high))
        }
        return result
    }

    package static func apply(_ suggestions: [AISetSuggestion], to log: inout TrainingLog, now: Date = .now) -> Int {
        guard !suggestions.isEmpty else { return 0 }
        var applied = 0
        var touchedPrograms: Set<UUID> = []
        for suggestion in suggestions where suggestion.isValid {
            guard let programIndex = log.programs.firstIndex(where: { $0.id == suggestion.programID && !$0.record.isDeleted }),
                  let stepIndex = log.programs[programIndex].steps.firstIndex(where: { $0.id == suggestion.stepID }),
                  let liftIndex = log.programs[programIndex].steps[stepIndex].exercises.firstIndex(where: { $0.id == suggestion.placementID }) else { continue }
            var lift = log.programs[programIndex].steps[stepIndex].exercises[liftIndex]
            guard lift.exerciseID == suggestion.exerciseID,
                  (suggestion.weightIncrementKg ?? 2.5) == lift.weightIncrementKg,
                  suggestion.targetSets == lift.sets, suggestion.targetLow == lift.low, suggestion.targetHigh == lift.high,
                  let basis = log.scopedProgressionMatches(for: lift, programID: suggestion.programID, stepID: suggestion.stepID, placementID: lift.id, exerciseID: lift.exerciseID).first,
                  basis.entry.id == suggestion.basisWorkoutID, basis.entry.record.updatedAt == suggestion.basisRevision else { continue }
            guard lift.suggestionReps == nil && lift.suggestionWeightKg == nil else { continue }
            lift.aiSuggestion = suggestion
            log.programs[programIndex].steps[stepIndex].exercises[liftIndex] = lift
            touchedPrograms.insert(suggestion.programID)
            applied += 1
        }
        for programID in touchedPrograms {
            guard let program = log.programs.first(where: { $0.id == programID }) else { continue }
            log.saveProgram(program, on: now)
        }
        return applied
    }

    private static func hasFreshSuggestion(_ suggestion: AISetSuggestion?, programID: UUID, stepID: UUID, lift: Exercise, basisWorkoutID: UUID, basisRevision: Date, now: Date) -> Bool {
        guard let suggestion, suggestion.isValid,
              suggestion.programID == programID,
              suggestion.stepID == stepID,
              suggestion.placementID == lift.id,
              suggestion.exerciseID == lift.exerciseID,
              (lift.low...lift.high).contains(suggestion.reps),
              suggestion.targetSets == lift.sets, suggestion.targetLow == lift.low, suggestion.targetHigh == lift.high,
              suggestion.basisRevision == basisRevision,
              (suggestion.weightIncrementKg ?? 2.5) == lift.weightIncrementKg,
              suggestion.basisWorkoutID == basisWorkoutID else { return false }
        let age = now.timeIntervalSince(suggestion.generatedAt)
        return age >= -clockSkewTolerance && age < refreshInterval
    }

    private static func key(placementID: String, exerciseID: UUID) -> String {
        placementID + "|" + exerciseID.uuidString.lowercased()
    }

    private static func latestWorkingWeight(_ request: AIProgressionRequest) -> Double? {
        request.recentSessions.first?.sets.compactMap(\.weightKg).last
    }

    private static func trimmedReason(_ reason: String) -> String {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count <= 240 { return trimmed }
        return String(trimmed.prefix(240)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? Double, value.isFinite, value.rounded() == value { return Int(value) }
        if let value = value as? NSNumber {
            let double = value.doubleValue
            guard double.isFinite, double.rounded() == double else { return nil }
            return value.intValue
        }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if value is NSNull { return nil }
        if let value = value as? Double { return value.isFinite ? value : nil }
        if let value = value as? Int { return Double(value) }
        if let value = value as? NSNumber {
            let double = value.doubleValue
            return double.isFinite ? double : nil
        }
        return nil
    }

    private static func jsonObject(in response: String) -> [String: Any]? {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}") ,
              start <= end,
              let data = String(trimmed[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }
}
