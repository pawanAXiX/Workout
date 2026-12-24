import Foundation
import Testing
@testable import WorkoutCore

@Test func equipmentLoadsAreConservativeAndBackwardCompatible() throws {
    var inventory = EquipmentLoadInventory()
    inventory.dumbbellsKg = [5, 7.5, 10]
    inventory.platesKg = [2.5, 5, 10]
    #expect(inventory.achievable(9, equipment: .dumbbells) == 7.5)
    #expect(inventory.achievable(4, equipment: .dumbbells) == nil)
    #expect(inventory.achievable(42, equipment: .barbell) == 40)
    #expect(inventory.achievable(15, equipment: .barbell) == nil)
    #expect(inventory.achievable(23, equipment: .cables) == 23)
    let original = EquipmentProfile(name: "Old profile", equipment: [.dumbbells])
    let decoded = try JSONDecoder().decode(EquipmentProfile.self, from: JSONEncoder().encode(original))
    #expect(decoded.loadInventory == nil)
    var profile = original; profile.loadInventory = inventory
    #expect(try JSONDecoder().decode(EquipmentProfile.self, from: JSONEncoder().encode(profile)) == profile)
}

@Test func starterProgramUsesSelectedEquipmentAndUniquePlacements() throws {
    var preferences = TrainingPreferences()
    preferences.equipment = [.bodyweight, .dumbbells]
    preferences.experience = .beginner
    let plan = try #require(StarterProgram.make(preferences: preferences, days: 3))
    #expect(plan.isValid)
    #expect(plan.steps.count == 7)
    #expect(plan.steps.filter { !$0.isRest }.count == 3)
    let lifts = plan.steps.flatMap(\.exercises)
    #expect(lifts.allSatisfy { $0.sets == 2 })
    #expect(lifts.allSatisfy { ExerciseEquipment.required(for: $0).map(preferences.equipment.contains) == true })
    #expect(Set(lifts.map(\.id)).count == lifts.count)
}

@Test func healthMapSeparatesPlanAndLoggedWeek() {
    let lift = Exercise("Push-Up", 3, 8, 12, muscles: [.chest])
    let session = TrainingSession(name: "Push", focus: "", exercises: [lift])
    let program = Program(name: "Test", steps: [session])
    let now = Date()
    var entry = WorkoutEntry(programID: program.id, step: 0, cycle: 0, started: now.addingTimeInterval(-120), session: session)
    entry.completed = now
    entry.energy = 4
    entry.sets[lift.id] = [.init(reps: 8, weight: nil)]
    var log = TrainingLog(program: program)
    log.history = [entry]
    let map = ProgramHealthMap(log: log, date: now)
    #expect(map.workouts == 1)
    #expect(map.energy == 4)
    #expect(map.soreness == nil)
    #expect(map.groups.first { $0.muscle == .chest }?.plannedSets == 3)
    #expect(map.groups.first { $0.muscle == .chest }?.loggedSets == 1)
}

@Test func coachReceiptPreservesBeforeAndAfter() throws {
    let lift = Exercise("Push-Up", 3, 8, 12)
    let before = Program(name: "Test", steps: [TrainingSession(name: "Push", focus: "", exercises: [lift])])
    var after = before
    after.steps[0].exercises[0].sets = 4
    let receipt = CoachChangeReceipt(before: before, after: after, reason: "Review", date: .now)
    let decoded = try JSONDecoder().decode(CoachChangeReceipt.self, from: JSONEncoder().encode(receipt))
    #expect(decoded.steps.first?.before.first?.sets == 3)
    #expect(decoded.steps.first?.after.first?.sets == 4)
    #expect(decoded.rationale == "Review")
}
