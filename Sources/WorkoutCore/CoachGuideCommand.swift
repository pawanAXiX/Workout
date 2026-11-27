import Foundation

extension CoachAction {
    /// Fast path for an explicit guide search with a fully resolved scope. Other
    /// conversation, including combined changes, goes through the normal model.
    package static func guideCommand(_ input: String, in log: TrainingLog) -> CoachAction? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...400).contains(text.count), !text.contains(where: \.isNewline) else { return nil }
        let pattern = #"(?i)^(?:please\s+)?(?:find|look\s+up|search\s+for|sync|show\s+me)\s+(?:(only\s+missing|missing|all)\s+|(?:a|an)\s+)?(?:exercise\s+|workout\s+|form\s+|technique\s+)?(?:video\s+guides?|guide\s+videos?|guides?|videos?)(?:\s+(?:for|on)\s+(.+?))?(?:\s+at\s+(exact|balanced|broad|very\s+low)(?:\s+confidence)?)?[.!?]?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func field(_ index: Int) -> String? {
            Range(result.range(at: index), in: text).map { String(text[$0]).trimmingCharacters(in: .whitespaces) }
        }
        let scope: WorkoutVideoScope = field(1)?.lowercased().contains("missing") == true ? .missing : .all
        let match = field(3).flatMap {
            let normalized = $0.lowercased().filter { !$0.isWhitespace }
            return normalized == "verylow" ? .veryLow : WorkoutVideoMatch(rawValue: normalized)
        }
        guard let targets = field(2) else {
            guard field(1) != nil else { return nil }
            return CoachAction(kind: .syncWorkoutVideo, videoScope: scope, videoMatch: match)
        }
        if ["all exercises", "every exercise", "all workouts", "every workout"].contains(targets.lowercased()) {
            return CoachAction(kind: .syncWorkoutVideo, videoScope: scope, videoMatch: match)
        }

        let exercises = Dictionary(uniqueKeysWithValues: log.videoExerciseNames.map { (Exercise.key($0), $0) })
        let sessions = log.programs.filter { !$0.record.isDeleted }.flatMap(\.steps)
            + log.visibleHistory.map(\.session) + [log.active?.session].compactMap { $0 }
        var workouts: [String: String] = [:]
        for session in sessions where !session.isRest { workouts[Exercise.key(session.name)] = session.name }

        func actionFor(_ values: [String]) -> CoachAction? {
            var selectedWorkouts: [String] = []
            var selectedExercises: [String] = []
            var seen = Set<String>()
            for value in values {
                let key = Exercise.key(value)
                guard !key.isEmpty else { return nil }
                if !seen.insert(key).inserted { continue }
                switch (workouts[key], exercises[key]) {
                case let (name?, nil): selectedWorkouts.append(name)
                case let (nil, name?): selectedExercises.append(name)
                default: return nil
                }
            }
            return CoachAction(kind: .syncWorkoutVideo, workouts: selectedWorkouts, exercises: selectedExercises,
                               videoScope: scope, videoMatch: match)
        }
        if let single = actionFor([targets]) { return single }
        let items = targets.replacingOccurrences(of: #"(?i)\s+and\s+|,\s*(?:and\s+)?"#, with: "\n", options: .regularExpression)
            .split(separator: "\n").map(String.init)
        if (2...10).contains(items.count) { return actionFor(items) }
        let explicitVideo = #"(?i)\b(?:a|an)\s+(?:form\s+|technique\s+)?video\s+(?:for|on)\s+"#
        let ambiguous = #"(?i)\b(?:my|your|this|that|these|those|today|tomorrow|next|workout|program|routine|then)\b"#
        guard scope == .all, (2...100).contains(targets.count),
              text.range(of: explicitVideo, options: .regularExpression) != nil,
              targets.range(of: ambiguous, options: .regularExpression) == nil,
              targets.range(of: #"^[\p{L}\p{N}][\p{L}\p{N} ()’'/-]*$"#, options: .regularExpression) != nil else { return nil }
        return CoachAction(kind: .syncWorkoutVideo, exercise: targets, videoScope: scope, videoMatch: match)
    }
}

extension CoachMessage {
    /// Models sometimes emit one identical-scope search per lift. Keep all
    /// requested lifts in one batch so the first lookup does not mask the rest.
    package mutating func combineGuideSearches() {
        guard let controls, let actions = controls.actions else { return }
        let searches = actions.filter { $0.kind == .syncWorkoutVideo }
        guard let first = searches.first, searches.count > 1,
              searches.allSatisfy({ ($0.videoScope ?? .all) == (first.videoScope ?? .all) && $0.videoMatch == first.videoMatch })
        else { return }

        func targets(_ search: CoachAction) -> [String] {
            (search.exercises ?? []) + [search.exercise].compactMap { $0 }
        }
        let searchesEntireLibrary = searches.contains { ($0.workouts ?? []).isEmpty && targets($0).isEmpty }
        var batch = first
        batch.exercise = nil
        batch.workouts = searchesEntireLibrary ? nil : searches.flatMap { $0.workouts ?? [] }
        batch.exercises = searchesEntireLibrary ? nil : searches.flatMap(targets)
        var merged: [CoachAction] = []
        var inserted = false
        for action in actions {
            if action.kind != .syncWorkoutVideo {
                merged.append(action)
            } else if !inserted {
                merged.append(batch)
                inserted = true
            }
        }
        carriedActions = merged
        carriedSequenceComplete = controls.completeActionSequence
    }
}
