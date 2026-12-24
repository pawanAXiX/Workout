#if os(iOS)
import Foundation
import WorkoutCore

extension WorkoutStore {
    func refreshAISetSuggestionsIfNeeded(now: Date = .now) {
        #if WORKOUT_TEST
        return
        #else
        #if DEBUG
        if QualityLaunch.enabled { return }
        #endif
        guard log.progressionMethod == .classic, isReady, storageFailure == nil else { return }
        guard progressionSuggestionTask == nil else { return }
        guard let provider = log.activeProvider else { return }
        guard coachWorkspace.consentedProviders.contains(provider.id) else { return }
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        guard privacy.workouts, privacy.program else { return }
        guard let client = coachClient(provider, reportMissingKey: false) else { return }
        let snapshot = log
        let requests = AIProgressionSuggestions.requests(for: snapshot, now: now)
        guard !requests.isEmpty else { return }
        let fingerprint = provider.id.uuidString + ":" + provider.model + ":" + requests.map { "\($0.programID.uuidString)|\($0.stepID.uuidString)|\($0.placementID)|\($0.exerciseID.uuidString)|\($0.previousWorkoutID?.uuidString ?? "none")|\($0.basisRevision?.timeIntervalSince1970 ?? 0)|\($0.sets)|\($0.low)|\($0.high)|\($0.weightIncrementKg)" }.joined(separator: ";")
        if fingerprint == progressionSuggestionFingerprint, let retryAfter = progressionSuggestionRetryAfter, now < retryAfter { return }
        progressionSuggestionFingerprint = fingerprint
        progressionSuggestionRetryAfter = now.addingTimeInterval(300)
        let system = AIProgressionSuggestions.systemPrompt(for: requests)
        let messages = AIProgressionSuggestions.messages(for: requests, today: now)
        let requestID = UUID()
        progressionSuggestionRequestID = requestID
        progressionSuggestionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.progressionSuggestionRequestID == requestID {
                    self.progressionSuggestionTask = nil
                    self.progressionSuggestionRequestID = nil
                }
            }
            do {
                let response = try await client.send(system: system, messages: messages)
                try Task.checkCancellation()
                let privacy = self.log.coachPrivacy ?? CoachPrivacy()
                guard self.log.activeProvider?.id == provider.id,
                      self.log.activeProvider?.model == provider.model,
                      self.coachWorkspace.consentedProviders.contains(provider.id),
                      privacy.workouts, privacy.program else { return }
                let suggestions = AIProgressionSuggestions.parse(response, for: requests, now: .now)
                guard !suggestions.isEmpty else { return }
                var updated = self.log
                let applied = AIProgressionSuggestions.apply(suggestions, to: &updated, now: .now)
                guard applied > 0 else { return }
                guard !Task.isCancelled else { return }
                _ = self.commit(updated, notifyCloud: false, reportFailure: false)
            } catch {
                // Deterministic fallback remains active; silently ignore AI refresh failures.
            }
        }
        #endif
    }

    func cancelProgressionSuggestionRefresh() {
        progressionSuggestionTask?.cancel()
        progressionSuggestionTask = nil
        progressionSuggestionRequestID = nil
        progressionSuggestionFingerprint = nil
        progressionSuggestionRetryAfter = nil
    }
}
#endif
