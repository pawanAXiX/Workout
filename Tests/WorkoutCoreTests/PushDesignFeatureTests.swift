import Foundation
import Testing
@testable import WorkoutCore

private func sampleLog() -> TrainingLog {
    let a = Exercise("Dumbbell Bench Press", 2, 8, 12, compound: true, muscles: [.chest, .triceps])
    let b = Exercise("Cable Row", 2, 8, 12, compound: true, muscles: [.back, .biceps])
    let c = Exercise("Dumbbell Curl", 2, 8, 12, muscles: [.biceps])
    var program = Program(name: "Test", steps: [.init(name: "Upper", focus: "Upper body", exercises: [a, b, c])])
    program.closedDays = []
    return TrainingLog(program: program)
}

@Test func equipmentLocationsValidateAndRoundTripWithoutChangingPrograms() throws {
    var log = sampleLog()
    let original = try WorkoutFiles.json(log.program)
    let home = EquipmentProfile(name: "Home", equipment: [.dumbbells, .bodyweight])
    try log.saveEquipmentProfile(home)
    #expect(log.selectedEquipmentProfile?.id == home.id)
    #expect(try WorkoutFiles.json(log.program) == original)
    #expect(throws: FileFormatError.self) { try log.saveEquipmentProfile(.init(name: " home ", equipment: [.cables])) }
    #expect(throws: FileFormatError.self) { try log.saveEquipmentProfile(.init(name: "Empty", equipment: [])) }
    let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(restored.isValid)
    #expect(restored.selectedEquipmentProfile == home)
    log.removeEquipmentProfile(home.id)
    #expect(log.selectedEquipmentProfile == nil && log.equipmentProfiles.isEmpty)
    #expect(throws: FileFormatError.self) { try log.selectEquipmentProfile(home.id) }
    // Old backups with no optional settings remain readable.
    let legacy = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(sampleLog()))
    #expect(legacy.equipmentProfiles.isEmpty && legacy.isValid)
}

@Test func equipmentSuggestionsRespectLocationIdentityAndUnknownMovements() throws {
    let home = EquipmentProfile(name: "Home", equipment: [.dumbbells, .bodyweight])
    let source = Exercise("Barbell Bench Press", 3, 8, 12, compound: true, muscles: [.chest, .triceps])
    let dumbbell = Exercise("Dumbbell Bench Press", 3, 8, 12, compound: true, muscles: [.chest, .triceps])
    let cable = Exercise("Cable Fly", 3, 8, 12, muscles: [.chest])
    let unknown = Exercise("Custom press", 3, 8, 12, muscles: [.chest])
    let results = ExerciseEquipment.alternatives(for: source, in: [source, cable, dumbbell, dumbbell, unknown], profile: home)
    #expect(results.count == 1 && results.first?.exerciseID == dumbbell.exerciseID)
    #expect(ExerciseEquipment.compatibility(source, profile: home) == .unavailable)
    #expect(ExerciseEquipment.compatibility(unknown, profile: home) == .unknown)
    #expect(ExerciseEquipment.compatibility(Exercise("Pull-Up", 3, 8, 12), profile: home) == .unknown)
    #expect(ExerciseEquipment.alternatives(for: source, in: [cable], profile: nil).count == 1)
}

@Test func rollingWorkloadUsesCalendarDaysAndExcludesFutureDeletedWarmupAndDraftSets() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
    let date = try #require(calendar.date(from: .init(year: 2026, month: 11, day: 27, hour: 12)))
    var log = sampleLog()
    let lift = log.program.steps[0].exercises[0]
    func workout(daysAgo: Int, hour: Int = 10) -> WorkoutEntry {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: date))!
        let start = calendar.date(byAdding: .hour, value: hour, to: day)!
        var entry = WorkoutEntry(programID: log.program.id, step: 0, cycle: 0, started: start, session: log.program.steps[0])
        entry.completed = start.addingTimeInterval(60)
        entry.sets[lift.id] = [.init(reps: 10, weight: 20), .init(reps: 5, weight: 10, isWarmup: true)]
        return entry
    }
    var deleted = workout(daysAgo: 2); deleted.record.isDeleted = true
    var draft = workout(daysAgo: 0); draft.completed = nil
    log.history = [workout(daysAgo: 6), workout(daysAgo: 0), workout(daysAgo: 7), workout(daysAgo: 13), workout(daysAgo: 14), workout(daysAgo: 0, hour: 18), deleted, draft]
    let result = RollingTrainingSummary(log: log, date: date, calendar: calendar)
    #expect(result.workouts == 2 && result.workingSets == 2)
    #expect(result.volumeKg == 400 && result.previousWorkingSets == 2)
    #expect(result.muscles.first { $0.muscle == .chest }?.sets == 2)
    #expect(result.muscles.first { $0.muscle == .triceps }?.sets == 2)
    #expect(result.trainingDays.count == 2)
}

@Test func supersetsAlternateAndRestAtTheEndOfTheRound() throws {
    var log = sampleLog()
    let date = try #require(DayKey.date(from: "2026-11-27"))
    log.advance(on: date)
    let exercises = try #require(log.active?.session.exercises)
    let a = exercises[0], b = exercises[1], c = exercises[2]
    try log.setSuperset(exerciseID: a.id, partnerID: b.id, permanently: true)
    #expect(log.program.steps[0].exercises[0].supersetID != nil)
    #expect(log.active?.supersetPartner(for: log.active!.session.exercises[0])?.id == b.id)
    let pairedA = log.active!.session.exercises[0]
    let pairedB = log.active!.session.exercises[1]
    log.record(.init(reps: 5, weight: 10, isWarmup: true), for: a.id, at: date)
    #expect(log.restDeadline == date.addingTimeInterval(60))
    log.record(.init(reps: 10, weight: 20), for: a.id, at: date)
    #expect(log.restDeadline == nil)
    #expect(log.active?.nextSupersetExercise(after: pairedA)?.id == b.id)
    log.record(.init(reps: 10, weight: 20), for: b.id, at: date)
    #expect(log.restDeadline == date.addingTimeInterval(Double(b.restSeconds)))
    #expect(log.active?.nextSupersetExercise(after: pairedB)?.id == a.id)
    #expect(throws: FileFormatError.self) { try log.setSuperset(exerciseID: a.id, partnerID: c.id, permanently: false) }
    let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(restored.isValid && restored.active?.session.exercises[0].supersetID == pairedA.supersetID)
}

@Test func supersetUnequalSetCountsAndRemovingPairRemainUsable() throws {
    var log = sampleLog()
    log.programs[0].steps[0].exercises[1].sets = 1
    let date = try #require(DayKey.date(from: "2026-11-27"))
    log.advance(on: date)
    let lifts = log.active!.session.exercises
    try log.setSuperset(exerciseID: lifts[0].id, partnerID: lifts[1].id, permanently: false)
    try log.setSuperset(exerciseID: lifts[0].id, partnerID: nil, permanently: false)
    #expect(log.active?.session.exercises.allSatisfy { $0.supersetID == nil } == true)
    try log.setSuperset(exerciseID: lifts[0].id, partnerID: lifts[1].id, permanently: false)
    log.record(.init(reps: 8, weight: 20), for: lifts[0].id, at: date)
    log.record(.init(reps: 8, weight: 20), for: lifts[1].id, at: date)
    log.record(.init(reps: 8, weight: 20), for: lifts[0].id, at: date)
    #expect(log.restDeadline != nil)
    #expect(log.active?.nextSupersetExercise(after: log.active!.session.exercises[0]) == nil)
    #expect(log.program.steps[0].exercises.allSatisfy { $0.supersetID == nil })
}

@Test func supersetResumeAndCoachChooseTheUnfinishedHalfOfARound() throws {
    var log = sampleLog()
    let date = try #require(DayKey.date(from: "2026-11-27"))
    log.advance(on: date)
    let lifts = log.active!.session.exercises
    try log.setSuperset(exerciseID: lifts[0].id, partnerID: lifts[1].id, permanently: false)
    log.record(.init(reps: 8, weight: 20), for: lifts[0].id, at: date)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(restored.active?.recommendedNextExercise?.id == lifts[1].id)
    #expect(try CoachAction(kind: .getWorkoutSetPlan).activeSetExercise(in: restored).id == lifts[1].id)
    try log.removeSessionExercise(lifts[1].id)
    #expect(log.active?.session.exercises.first?.supersetID == nil)
    #expect(log.active?.recommendedNextExercise?.id == lifts[0].id)
}

@Test func selectedEquipmentContextHonorsProgramPrivacyAndAllEquipmentChoice() throws {
    var log = sampleLog()
    var home = EquipmentProfile(name: "Private home", equipment: [.dumbbells])
    try log.saveEquipmentProfile(home)
    #expect(try CoachContextBuilder.build(log).contains("equipmentLocation"))
    try log.selectEquipmentProfile(nil)
    home.equipment.append(.bodyweight)
    try log.saveEquipmentProfile(home)
    #expect(log.selectedEquipmentProfile == nil)
    try log.selectEquipmentProfile(home.id)
    var privacy = CoachPrivacy()
    privacy.program = false
    log.coachPrivacy = privacy
    #expect(try !CoachContextBuilder.build(log).contains("Private home"))
    let state = try CoachAppState.read(.init(kind: .getAppState), log: log, workspace: nil, runtime: nil, conversationID: nil)
    #expect(!state.contains("Private home") && !state.contains("equipmentProfiles"))
}
