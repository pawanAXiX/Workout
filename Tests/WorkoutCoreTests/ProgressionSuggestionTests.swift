import Foundation
import Testing
@testable import WorkoutCore

private func day(_ offset: Int) -> Date {
    Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 1 + offset, hour: 12))!
}

private func finish(_ log: inout TrainingLog, on date: Date, setsByID: [String: [WorkingSet]]) {
    log.advance(on: date)
    guard var entry = log.active else { return }
    for lift in entry.session.exercises {
        if let sets = setsByID[lift.id] {
            entry.sets[lift.id] = sets
        }
    }
    entry.record.touch(date)
    log.active = entry
    log.finish(on: date)
}

private func working(_ reps: Int, _ weight: Double?, goodForm: Bool = true) -> WorkingSet {
    WorkingSet(reps: reps, weight: weight, goodForm: goodForm)
}

private func nextWorkout(_ log: inout TrainingLog, step: Int, after firstDay: Int) throws -> Date {
    for offset in firstDay..<(firstDay + 21) {
        let date = day(offset)
        if log.setOverride(on: date, step: step, today: date) {
            log.advance(on: date)
            if log.active?.session.id == log.program.steps[step].id { return date }
        }
    }
    throw FileFormatError.message("Could not start requested test workout.")
}

@Suite("ProgressionScopeTests")
struct ProgressionScopeTests {
    @Test func sameCanonicalLiftInDifferentStepsHasIndependentHistory() throws {
        var log = TrainingLog()
        let pushA = try #require(log.program.steps.first(where: { $0.name == "Push A" }))
        let shoulder = try #require(log.program.steps.first(where: { $0.name == "Shoulders + Chest" }))
        let strength = try #require(log.program.steps.first(where: { $0.name == "Legs A" }))
        let pushPress = try #require(pushA.exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        let shoulderPress = try #require(shoulder.exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        let strengthSquat = try #require(strength.exercises.first(where: { $0.name == "Barbell Squat" }))

        #expect(pushPress.exerciseID == shoulderPress.exerciseID)
        #expect(pushPress.id != shoulderPress.id)

        finish(&log, on: day(0), setsByID: [pushPress.id: [working(10, 30), working(10, 30), working(10, 30)]])

        let shoulderProgression = log.progression(for: shoulderPress, deload: false)
        #expect(shoulderProgression.previous.count == 3)
        #expect(shoulderProgression.previousExercise == "Incline Dumbbell Press")
        #expect(shoulderProgression.targets.first?.weight == 30)
        let shoulderEntry = WorkoutEntry(programID: log.program.id, step: 5, cycle: 0, started: day(2), session: shoulder)
        let shoulderHit = log.progression(for: shoulderPress, in: shoulderEntry, deload: false)
        #expect(shoulderHit.previousHit.isEmpty)
        #expect(shoulderHit.previousHitExercise == nil)

        // Shared history follows the canonical exercise even when prescriptions differ.
        var fourSetShoulder = shoulderPress
        fourSetShoulder.sets = 4
        let sharedTargets = log.progression(for: fourSetShoulder, in: shoulderEntry, deload: false)
        #expect(sharedTargets.previous.count == 3)
        #expect(sharedTargets.targets.count == 4)
        #expect(sharedTargets.targets.allSatisfy { $0.weight == 30 })

        let pushEntry = try #require(log.visibleHistory.first(where: { $0.session.id == pushA.id }))
        let pushHit = log.progression(for: pushPress, in: pushEntry, deload: false)
        #expect(pushHit.previousHit.count == 0) // excludes the workout being displayed
        var nextPushEntry = pushEntry
        nextPushEntry.record.id = UUID()
        nextPushEntry.started = day(2)
        let nextPushHit = log.progression(for: pushPress, in: nextPushEntry, deload: false)
        #expect(nextPushHit.previousHit.count == 3)
        #expect(nextPushHit.previousHit.allSatisfy { $0.weight == 30 })
        #expect(nextPushHit.previous.count == 3) // shared target history remains available

        let pushProgression = log.progression(for: pushPress, deload: false)
        #expect(pushProgression.previous.count == 3)
        #expect(pushProgression.previousExercise == "Incline Dumbbell Press")
        #expect(pushProgression.targets.first?.weight == 30)

        // Unrelated step remains unaffected.
        let squatProgression = log.progression(for: strengthSquat, deload: false)
        #expect(squatProgression.previous.isEmpty)
        #expect(squatProgression.targets.first?.reps == strengthSquat.low)
    }

    @Test func oneDaySwapDoesNotLeakSubstitutedHistoryAndClearsAI() throws {
        var log = TrainingLog()
        let pushAIndex = try #require(log.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let original = try #require(log.program.steps[pushAIndex].exercises.first(where: { $0.name == "Dumbbell Lateral Raises" }))
        let placementID = original.id
        let originalExerciseID = original.exerciseID

        finish(&log, on: day(0), setsByID: [placementID: [working(12, 10), working(12, 10), working(12, 10)]])

        let swapDay = try nextWorkout(&log, step: pushAIndex, after: 1)
        let bench = Exercise("Barbell Bench Press", 3, 8, 12, compound: true, muscles: [.chest, .triceps, .shoulders])
        let didSwapForDay = log.swap(placementID, with: bench, permanently: false)
        #expect(didSwapForDay)
        guard let active = log.active,
              let swapped = active.session.exercises.first(where: { $0.id == placementID }) else {
            Issue.record("Expected swapped active exercise")
            return
        }
        #expect(swapped.name == "Barbell Bench Press")
        #expect(swapped.aiSuggestion == nil)
        log.record(working(8, 60), for: placementID, at: swapDay)
        log.record(working(8, 60), for: placementID, at: swapDay)
        log.record(working(8, 60), for: placementID, at: swapDay)
        log.finish(on: swapDay)

        // Next planned Push A should be original DLR, and must ignore substituted bench press history.
        let planned = try #require(log.program.steps[pushAIndex].exercises.first(where: { $0.id == placementID }))
        #expect(planned.name == "Dumbbell Lateral Raises")
        #expect(planned.exerciseID == originalExerciseID)

        let progression = log.progression(for: planned, deload: false)
        #expect(progression.previousExercise == "Dumbbell Lateral Raises")
        #expect(progression.previous.count == 3)
        #expect(progression.previous.allSatisfy { $0.weight == 10 && $0.reps == 12 })
        #expect(progression.targets.first?.weight == 10)

        // Permanent swap clears AI suggestion and does not inherit old scoped history.
        var swappedLog = TrainingLog()
        let swappedPushAIndex = try #require(swappedLog.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let swappedPlacement = try #require(swappedLog.program.steps[swappedPushAIndex].exercises.first(where: { $0.id == placementID }))
        swappedLog.programs[swappedLog.programs.firstIndex(where: { $0.id == swappedLog.program.id })!].steps[swappedPushAIndex].exercises[swappedLog.program.steps[swappedPushAIndex].exercises.firstIndex(where: { $0.id == placementID })!].aiSuggestion = AISetSuggestion(placementID: placementID, programID: swappedLog.program.id, stepID: swappedLog.program.steps[swappedPushAIndex].id, exerciseID: swappedPlacement.exerciseID, reps: 10, weightKg: 9, reason: "old", generatedAt: day(0), basisWorkoutID: UUID())
        _ = try nextWorkout(&swappedLog, step: swappedPushAIndex, after: 2)
        let didSwapPermanently = swappedLog.swap(placementID, with: bench, permanently: true)
        #expect(didSwapPermanently)
        let permanent = try #require(swappedLog.program.steps[swappedPushAIndex].exercises.first(where: { $0.id == placementID }))
        #expect(permanent.name == "Barbell Bench Press")
        #expect(permanent.aiSuggestion == nil)
        let permanentProgression = swappedLog.progression(for: permanent, deload: false)
        #expect(permanentProgression.previous.isEmpty)
    }
    @Test func aiRequestsParserApplyFreshnessAndManualOverride() throws {
        var log = TrainingLog()
        log.progressionMethod = .classic
        let pushAIndex = try #require(log.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let pushA = log.program.steps[pushAIndex]
        let lift = try #require(pushA.exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        let placementID = lift.id

        // No history => no request.
        #expect(AIProgressionSuggestions.requests(for: log, now: day(10)).isEmpty)

        finish(&log, on: day(0), setsByID: [placementID: [working(10, 20), working(10, 20), working(10, 20)]])
        let requests = AIProgressionSuggestions.requests(for: log, now: day(1))
        let request = try #require(requests.first(where: { $0.placementID == placementID }))
        #expect(request.programID == log.program.id)
        #expect(request.stepID == pushA.id)
        #expect(request.placementID == placementID)
        #expect(request.exerciseID == lift.exerciseID)
        #expect(request.previousWorkoutID == log.visibleHistory.last?.id)
        #expect(request.recentSessions.count == 1)
        #expect(request.recentSessions.first?.sets.count == 3)
        #expect(request.recentSessions.first?.sets.first?.goodForm == true)

        // Manual suggestion excludes request.
        var manualLog = log
        let idx = try #require(manualLog.programs.firstIndex(where: { $0.id == manualLog.program.id }))
        manualLog.programs[idx].steps[pushAIndex].exercises[manualLog.program.steps[pushAIndex].exercises.firstIndex(where: { $0.id == placementID })!].suggestionReps = 9
        #expect(!AIProgressionSuggestions.requests(for: manualLog, now: day(1)).contains(where: { $0.placementID == placementID }))

        // Parser accepts valid suggestion and rejects invalid ones.
        let response = """
        Here you go:
        ```json
        {"suggestions":[
          {"placementID":"\(placementID)","exerciseID":"\(lift.exerciseID.uuidString)","reps":10,"weightKg":22.5,"reason":"All sets were completed with good form."},
          {"placementID":"wrong","exerciseID":"\(lift.exerciseID.uuidString)","reps":10,"weightKg":22.5,"reason":"bad id"},
          {"placementID":"\(placementID)","exerciseID":"\(lift.exerciseID.uuidString)","reps":10,"weightKg":22.5,"reason":"duplicate"},
          {"placementID":"\(placementID)","exerciseID":"\(UUID().uuidString)","reps":10,"weightKg":22.5,"reason":"wrong exercise"},
          {"placementID":"\(placementID)","exerciseID":"\(lift.exerciseID.uuidString)","reps":99,"weightKg":22.5,"reason":"out of range"}
        ]}
        ```
        """
        let parsed = AIProgressionSuggestions.parse(response, for: requests, now: day(1))
        #expect(parsed.count == 1)
        #expect(parsed.first?.reps == 10)
        #expect(parsed.first?.weightKg == 22.5)
        #expect(parsed.first?.basisWorkoutID == request.previousWorkoutID)

        // Out of bounds weight rejected.
        let badWeight = #"{"suggestions":[{"placementID":"\#(placementID)","exerciseID":"\#(lift.exerciseID.uuidString)","reps":10,"weightKg":999,"reason":"too much"}]}"#
        #expect(AIProgressionSuggestions.parse(badWeight, for: requests, now: day(1)).isEmpty)

        // Apply persists and does not alter history/active sets.
        let historyCount = log.visibleHistory.count
        let applied = AIProgressionSuggestions.apply(parsed, to: &log, now: day(1))
        #expect(applied == 1)
        #expect(log.visibleHistory.count == historyCount)
        #expect(log.active == nil)
        let stored = try #require(log.program.steps[pushAIndex].exercises.first(where: { $0.id == placementID }).map(\.aiSuggestion))
        #expect(stored == parsed.first)

        // JSON roundtrip preserves AI suggestion.
        let encoded = try JSONEncoder().encode(log)
        let decoded = try JSONDecoder().decode(TrainingLog.self, from: encoded)
        let restored = try #require(decoded.program.steps[pushAIndex].exercises.first(where: { $0.id == placementID }).map(\.aiSuggestion))
        #expect(restored == stored)

        // Fresh AI used by progression.
        let progression = decoded.progression(for: try #require(decoded.program.steps[pushAIndex].exercises.first(where: { $0.id == placementID })), deload: false, now: day(1))
        #expect(progression.targets.first?.reps == 10)
        #expect(progression.targets.first?.weight == 22.5)
        #expect(progression.message?.contains("AI suggestion") == true)
        #expect(progression.message?.contains("good form") == true)

        // Fresh AI avoids duplicate request.
        #expect(!AIProgressionSuggestions.requests(for: decoded, now: day(2)).contains { $0.placementID == placementID })

        // Stale AI is ignored.
        var stale = decoded
        let staleIdx = try #require(stale.programs.firstIndex(where: { $0.id == stale.program.id }))
        let liftIdx = try #require(stale.program.steps[pushAIndex].exercises.firstIndex(where: { $0.id == placementID }))
        stale.programs[staleIdx].steps[pushAIndex].exercises[liftIdx].aiSuggestion?.generatedAt = day(0).addingTimeInterval(-(AIProgressionSuggestions.refreshInterval + 10))
        let staleProgression = stale.progression(for: stale.program.steps[pushAIndex].exercises[liftIdx], deload: false, now: day(1))
        #expect(staleProgression.message?.contains("AI suggestion") != true)
        #expect(AIProgressionSuggestions.requests(for: stale, now: day(1)).contains { $0.placementID == placementID })

        // Mismatched basis is ignored.
        var mismatch = decoded
        mismatch.programs[staleIdx].steps[pushAIndex].exercises[liftIdx].aiSuggestion?.basisWorkoutID = UUID()
        let mismatchProgression = mismatch.progression(for: mismatch.program.steps[pushAIndex].exercises[liftIdx], deload: false, now: day(1))
        #expect(mismatchProgression.message?.contains("AI suggestion") != true)

        // Manual wins over fresh AI.
        var manualWins = decoded
        manualWins.programs[staleIdx].steps[pushAIndex].exercises[liftIdx].suggestionReps = 8
        manualWins.programs[staleIdx].steps[pushAIndex].exercises[liftIdx].suggestionWeightKg = 20
        let manualProgression = manualWins.progression(for: manualWins.program.steps[pushAIndex].exercises[liftIdx], deload: false, now: day(1))
        #expect(manualProgression.targets.first?.reps == 8)
        #expect(manualProgression.targets.first?.weight == 20)
        #expect(manualProgression.message?.contains("saved suggestion") == true)

        // New scoped workout changes basis and makes request due.
        var progressed = decoded
        let nextDay = try nextWorkout(&progressed, step: pushAIndex, after: 2)
        for _ in 0..<3 { progressed.record(working(10, 22.5), for: placementID, at: nextDay) }
        progressed.finish(on: nextDay)
        let dueAgain = try #require(AIProgressionSuggestions.requests(for: progressed, now: nextDay).first { $0.placementID == placementID })
        #expect(dueAgain.previousWorkoutID == progressed.visibleHistory.last?.id)
        #expect(dueAgain.previousWorkoutID != request.previousWorkoutID)
    }

    @Test func deterministicProgressionHandlesPoorFormNonUniformRaiseAndDeload() throws {
        var log = TrainingLog()
        log.progressionMethod = .classic
        let pushAIndex = try #require(log.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let lift = try #require(log.program.steps[pushAIndex].exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        let placementID = lift.id

        // Poor form: repeat weight/reps, no increase.
        finish(&log, on: day(0), setsByID: [placementID: [working(10, 20, goodForm: true), working(10, 20, goodForm: false), working(9, 20, goodForm: false)]])
        let poor = log.progression(for: lift, deload: false)
        #expect(poor.targets.first?.weight == 20)
        #expect(poor.targets.map(\.reps) == [9, 9, 9])
        #expect(poor.message?.lowercased().contains("good form") == true)

        // Non-uniform weight: do not raise.
        var nonUniform = TrainingLog()
        nonUniform.progressionMethod = .classic
        let nuPushAIndex = try #require(nonUniform.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let nuLift = try #require(nonUniform.program.steps[nuPushAIndex].exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        finish(&nonUniform, on: day(0), setsByID: [nuLift.id: [working(12, 20), working(12, 22.5), working(12, 20)]])
        let nonUniformProgression = nonUniform.progression(for: nuLift, deload: false)
        #expect(nonUniformProgression.targets.allSatisfy { $0.weight != 25 })
        #expect(nonUniformProgression.message?.lowercased().contains("uniform") == true)

        // Hit all top sets with good form and uniform load: raise 2.5 and reset to low.
        var raiseLog = TrainingLog()
        raiseLog.progressionMethod = .classic
        let rPushAIndex = try #require(raiseLog.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let rLift = try #require(raiseLog.program.steps[rPushAIndex].exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        finish(&raiseLog, on: day(0), setsByID: [rLift.id: [working(12, 20), working(12, 20), working(12, 20)]])
        let raised = raiseLog.progression(for: rLift, deload: false)
        #expect(raised.targets.allSatisfy { $0.weight == 22.5 && $0.reps == rLift.low })

        // Insufficient sets holds.
        var shortLog = TrainingLog()
        shortLog.progressionMethod = .classic
        let sPushAIndex = try #require(shortLog.program.steps.firstIndex(where: { $0.name == "Push A" }))
        let sLift = try #require(shortLog.program.steps[sPushAIndex].exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        finish(&shortLog, on: day(0), setsByID: [sLift.id: [working(12, 20), working(12, 20)]])
        let short = shortLog.progression(for: sLift, deload: false)
        #expect(short.targets.first?.weight == 20)
        #expect(short.targets[1].reps == sLift.high)
        #expect(short.message?.lowercased().contains("all planned sets") == true)

        // Deload reduces.
        let deload = shortLog.progression(for: sLift, deload: true)
        #expect(deload.targets.first?.reps == sLift.low)
        #expect(deload.targets.first?.weight == 16)
        #expect(deload.message?.lowercased().contains("deload") == true)
    }

    @Test func activeWorkoutTargetsAdaptFromCurrentSetsConservatively() throws {
        var log = TrainingLog()
        let step = try #require(log.program.steps.first(where: { $0.name == "Push A" }))
        let lift = try #require(step.exercises.first(where: { $0.name == "Incline Dumbbell Press" }))
        log.advance(on: day(0))
        log.record(working(10, 20), for: lift.id, at: day(0))
        let first = try #require(log.active)
        let afterOne = log.progression(for: lift, in: first, deload: false)
        #expect(afterOne.targets.first?.weight == 20)
        #expect(afterOne.targets[1].reps == lift.high)
        #expect(afterOne.previousHit.isEmpty)

        log.record(working(8, 20, goodForm: false), for: lift.id, at: day(0))
        let second = try #require(log.active)
        let afterPoorSet = log.progression(for: lift, in: second, deload: false)
        #expect(afterPoorSet.targets.first?.weight == 20)
        #expect(afterPoorSet.targets[2].reps == 8)
        #expect(afterPoorSet.targets.first?.weight != 22.5)

        var manual = lift
        manual.suggestionReps = 9
        manual.suggestionWeightKg = 17.5
        let manualProgression = log.progression(for: manual, in: second, deload: false)
        #expect(manualProgression.targets.first?.reps == 9)
        #expect(manualProgression.targets.first?.weight == 17.5)

        let deload = log.progression(for: lift, in: second, deload: true)
        #expect((deload.targets.first?.weight ?? 0) <= 20)
    }

    @Test func deloadKeepsTheSameBaselineAfterLoggingASet() throws {
        var log = TrainingLog()
        let lift = try #require(log.program.steps[0].exercises.first { $0.name == "Incline Dumbbell Press" })
        finish(&log, on: day(0), setsByID: [lift.id: (0..<3).map { _ in working(10, 20) }])
        var entry = WorkoutEntry(programID: log.program.id, step: 0, cycle: 0, started: day(2), session: log.program.steps[0], isDeload: true)
        entry.sets[lift.id] = [working(8, 16)]
        let result = log.progression(for: lift, in: entry, deload: true, now: day(2))
        #expect(result.targets[1].weight == 16)
    }
}
