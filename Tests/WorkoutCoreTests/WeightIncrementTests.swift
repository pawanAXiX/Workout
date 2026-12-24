import Foundation
import Testing
@testable import WorkoutCore

private func machineFixture() throws -> (TrainingLog, Exercise, Date) {
    var log = TrainingLog()
    log.progressionMethod = .classic
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let planIndex = try #require(log.programs.firstIndex { $0.id == log.selectedProgramID })
    let liftIndex = try #require(log.programs[planIndex].steps[0].exercises.firstIndex { $0.name == "Incline Dumbbell Press" })
    log.programs[planIndex].steps[0].exercises[liftIndex].machineWeightIncrement = true
    let lift = log.programs[planIndex].steps[0].exercises[liftIndex]
    var entry = WorkoutEntry(programID: log.program.id, step: 0, cycle: 0, started: now, session: log.program.steps[0])
    entry.completed = now
    entry.sets[lift.id] = (0..<lift.sets).map { _ in WorkingSet(reps: lift.high, weight: 20) }
    log.history = [entry]
    return (log, lift, now)
}

@Test func machineProgressionUsesFiveKgAndPreservesLegacyDefaults() throws {
    let (log, lift, _) = try machineFixture()
    let machine = log.progression(for: lift, deload: false)
    #expect(machine.targets.allSatisfy { $0.weight == 25 })
    #expect(log.progression(for: lift, deload: true).targets.first?.weight == 15)
    #expect(log.warmupTargets(for: lift, load: 25).allSatisfy { target in
        guard let weight = target.weight else { return false }
        return (25 - weight).truncatingRemainder(dividingBy: 5) == 0
    })
    var freeWeight = lift
    freeWeight.machineWeightIncrement = nil
    var restored = log
    restored.programs[0].steps[0].exercises[1] = freeWeight
    #expect(restored.progression(for: freeWeight, deload: false).targets.first?.weight == 22.5)
    let encoded = try JSONEncoder().encode(log)
    let decoded = try JSONDecoder().decode(TrainingLog.self, from: encoded)
    #expect(decoded.program.steps[0].exercises[1].machineWeightIncrement == true)
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(freeWeight)) as? [String: Any])
    json.removeValue(forKey: "machineWeightIncrement")
    let legacy = try JSONDecoder().decode(Exercise.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(legacy.weightIncrementKg == 2.5)
}

@Test func aiMachineSuggestionsRespectStepsAndInvalidateOldConfiguration() throws {
    var (log, lift, now) = try machineFixture()
    let requests = AIProgressionSuggestions.requests(for: log, now: now)
    let request = try #require(requests.first { $0.placementID == lift.id })
    #expect(request.weightIncrementKg == 5)
    #expect(AIProgressionSuggestions.messages(for: [request], today: now).first?.text.contains("\"weightIncrementKg\":5") == true)
    func parse(_ weight: Double) -> [AISetSuggestion] {
        let text = """
        {"suggestions":[{"placementID":"\(lift.id)","exerciseID":"\(lift.exerciseID)","reps":\(lift.low),"weightKg":\(weight),"reason":"Good form"}]}
        """
        return AIProgressionSuggestions.parse(text, for: [request], now: now)
    }
    #expect(parse(22.5).isEmpty)
    let accepted = try #require(parse(25).first)
    #expect(accepted.weightIncrementKg == 5)
    #expect(AIProgressionSuggestions.apply([accepted], to: &log, now: now) == 1)
    #expect(log.progression(for: lift, deload: false, now: now).targets.first?.weight == 25)
    let plan = try #require(log.programs.firstIndex { $0.id == log.selectedProgramID })
    log.programs[plan].steps[0].exercises[1].machineWeightIncrement = nil
    let changed = log.programs[plan].steps[0].exercises[1]
    #expect(log.progression(for: changed, deload: false, now: now).targets.first?.weight == 22.5)
    #expect(AIProgressionSuggestions.requests(for: log, now: now).contains { $0.placementID == lift.id })
    #expect(AIProgressionSuggestions.apply([accepted], to: &log, now: now) == 0)
    var incomplete = request
    incomplete.recentSessions[0].sets[0].goodForm = false
    let raw = """
    {"suggestions":[{"placementID":"\(lift.id)","exerciseID":"\(lift.exerciseID)","reps":\(lift.low),"weightKg":25,"reason":"Increase"}]}
    """
    #expect(AIProgressionSuggestions.parse(raw, for: [incomplete], now: now).isEmpty)
}

@Test func machineSettingUpdatesOnlyMatchingRunningAndPlannedPlacement() throws {
    var (log, lift, now) = try machineFixture()
    var entry = try #require(log.history.first)
    entry.record.id = UUID()
    entry.completed = nil
    log.active = entry
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let before = try encoder.encode(log.history)
    try log.setMachineWeightIncrement(true, workoutID: entry.id, placementID: lift.id, exerciseID: lift.exerciseID, permanent: true, now: now)
    #expect(log.active?.session.exercises[1].weightIncrementKg == 5)
    #expect(log.program.steps[0].exercises[1].weightIncrementKg == 5)
    #expect(try encoder.encode(log.history) == before)
    try log.setMachineWeightIncrement(false, workoutID: entry.id, placementID: lift.id, exerciseID: lift.exerciseID, permanent: false, now: now)
    #expect(log.active?.session.exercises[1].weightIncrementKg == 2.5)
    #expect(log.program.steps[0].exercises[1].weightIncrementKg == 5)
    #expect(throws: FileFormatError.self) {
        try log.setMachineWeightIncrement(true, workoutID: UUID(), placementID: lift.id, exerciseID: lift.exerciseID, permanent: true, now: now)
    }
    var swapped = try #require(log.active)
    let replacement = lift.replacingLift(with: Exercise("Machine Chest Press", 3, 8, 10))
    swapped.session.exercises[1] = replacement
    log.active = swapped
    try log.setMachineWeightIncrement(true, workoutID: swapped.id, placementID: replacement.id, exerciseID: replacement.exerciseID, permanent: false, now: now)
    #expect(log.active?.session.exercises[1].machineWeightIncrement == true)
    #expect(log.program.steps[0].exercises[1].exerciseID == lift.exerciseID)
}
