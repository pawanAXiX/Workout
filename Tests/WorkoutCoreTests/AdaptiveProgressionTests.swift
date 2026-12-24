import Foundation
import Testing
@testable import WorkoutCore

@Suite("Adaptive targets and exercise relationships")
struct AdaptiveProgressionTests {
    private let log = TrainingLog()
    private var lift: Exercise { log.program.steps[0].exercises[1] }

    private func session(_ day: Int, weight: Double = 30, program: UUID? = nil) -> WorkoutEntry {
        let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(day * 86400))
        var entry = WorkoutEntry(programID: program ?? log.program.id, step: 0, cycle: day, started: date, session: log.program.steps[0])
        entry.completed = date
        entry.sets[lift.id] = (0..<lift.sets).map { _ in WorkingSet(reps: lift.high, weight: weight) }
        return entry
    }

    @Test func reportedEffortAndSmallestAvailableIncrease() throws {
        var copy = log
        var rated = session(2)
        rated.sets[lift.id] = (0..<lift.sets).map { _ in WorkingSet(reps: lift.high, weight: 30, rir: 1) }
        copy.history = [rated]
        #expect(copy.progressionMethod == .adaptive)
        #expect(copy.progression(for: lift, deload: false).targets.allSatisfy { $0.reps == lift.low && $0.weight == 32.5 })
        var profile = EquipmentProfile(name: "Gym", equipment: [.dumbbells])
        var inventory = EquipmentLoadInventory()
        inventory.dumbbellsKg = [33, 31, 30]
        profile.loadInventory = inventory
        try copy.saveEquipmentProfile(profile)
        #expect(copy.progression(for: lift, deload: false).targets.first?.weight == 31)
        inventory.dumbbellsKg = [30, 35]
        profile.loadInventory = inventory
        try copy.saveEquipmentProfile(profile)
        #expect(copy.progression(for: lift, deload: false).targets.allSatisfy { $0.weight == 30 && $0.reps == lift.high })
        inventory.dumbbellsKg = [35]
        profile.loadInventory = inventory
        try copy.saveEquipmentProfile(profile)
        #expect(copy.progression(for: lift, deload: false).targets.first?.loadUnavailable == true)
    }

    @Test func distinctProgramPlacementAndPrescriptionCannotQualify() {
        for kind in 0...8 {
            var earlier = session(1)
            switch kind {
            case 0: earlier = session(1, program: UUID())
            case 1: earlier.session.record.id = UUID()
            case 2: earlier.session.exercises[1].definitionID = UUID()
            case 3: earlier.session.exercises[1].low += 1
            case 4: earlier.sets[lift.id]?[0] = WorkingSet(reps: lift.high, weight: 30, goodForm: false)
            case 5: earlier.sets[lift.id]?.removeLast()
            case 6: earlier.isDeload = true
            case 7: earlier.completed = nil
            default: earlier.record.isDeleted = true
            }
            var copy = log
            copy.history = [session(2), earlier]
            #expect(copy.progression(for: lift, deload: false).targets.first?.weight == 30)
        }
    }

    @Test func oneRepAcrossTheWorkoutAndNoLiveEscalation() {
        var copy = log
        var baseline = session(1)
        baseline.sets[lift.id]?[1] = WorkingSet(reps: lift.low, weight: 30)
        copy.history = [baseline]
        let next = copy.progression(for: lift, deload: false)
        #expect(next.targets.map(\.reps) == [lift.high, lift.low + 1, lift.high])
        var active = session(2)
        active.completed = nil
        active.sets[lift.id] = [WorkingSet(reps: lift.low, weight: 25, goodForm: false)]
        let live = copy.nextWorkingTarget(for: lift, in: active)
        #expect(live?.reps == lift.low && live?.weight == 25)
        #expect(copy.progression(for: lift, in: active, deload: true).targets.first?.weight == 24)
    }

    @Test func chronologyAndMixedSets() {
        var copy = log
        var recent = session(2)
        recent.sets[lift.id]?[1] = WorkingSet(reps: lift.high, weight: 27.5)
        copy.history = [recent, session(1, weight: 25)]
        #expect(copy.progression(for: lift, deload: false).targets.map(\.weight) == [30, 27.5, 30])
        #expect(copy.progression(for: lift, in: recent, deload: false).previous.first?.weight == 25)
    }

    @Test func duplicateNamesNeverMergeChartOrRecordIdentities() throws {
        var copy = log
        var second = session(2)
        second.session.exercises[1].definitionID = UUID()
        copy.history = [session(1), second]
        #expect(copy.records().count == 2)
        #expect(InsightsCalculator.exerciseProgress(copy.history, exerciseName: lift.name).isEmpty)
        #expect(InsightsCalculator.exerciseProgress(copy.history, exerciseName: "Renamed", exerciseID: lift.exerciseID).count == 1)
        #expect(throws: FileFormatError.self) { try CoachInsights.selectedOption(lift.name, log: copy) }
        let selected = try CoachInsights.selectedOption(lift.exerciseID.uuidString, log: copy)
        #expect(selected?.id == lift.exerciseID)
    }

    @Test func pairedPlateCombinationsAndManualOverrides() throws {
        var barbell = lift
        barbell.name = "Barbell squat"
        var inventory = EquipmentLoadInventory()
        inventory.platesKg = [5, 2, 1.25]
        #expect(inventory.nextLoad(after: 30, for: barbell) == 30.5)
        var copy = log
        copy.history = [session(1), session(2)]
        copy.progressionMethod = .adaptive
        copy.programs[0].steps[0].exercises[1].suggestionWeightKg = 22
        let restored = try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(copy))
        #expect(restored.settings?.progressionMethod == .adaptive)
        #expect(restored.progression(for: lift, deload: false).targets.first?.weight == 22)
    }

    @Test func manualRatingRequiredForLoadIncrease() throws {
        var copy = log
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        copy.active = WorkoutEntry(programID: log.program.id, step: 0, cycle: 1, started: date, session: log.program.steps[0])
        for rating in [1, 2, 0] {
            copy.record(WorkingSet(reps: lift.high, weight: 30), for: lift.id, at: date, reportedRIR: rating)
        }
        let entry = try #require(copy.active)
        let last = try #require(entry.workingSets(for: lift).last)
        #expect(last.reportedRIR == 0)
        try copy.editActiveSet(workoutID: entry.id, exerciseID: lift.id, setID: last.id, expectedRevision: last.record.updatedAt,
                               reps: lift.high, weight: 30, warmup: false, goodForm: true, reportedRIR: 2)
        var rated = try #require(copy.active)
        rated.completed = date
        copy.active = nil
        copy.history = [rated]
        let roundTrip = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(copy))
        #expect(roundTrip.progression(for: lift, deload: false).targets.first?.weight == 32.5)
        for rating in [nil, 0, 2] as [Int?] {
            var test = WorkingSet(reps: lift.high, weight: 30, rir: rating)
            if rating == 2 { test.recommendedReps = lift.high + 2 }
            copy.history[0].sets[lift.id]?[2] = test
            #expect(copy.progression(for: lift, deload: false).targets.first?.weight == 30)
        }
    }

    @Test func stalledAndFailedExposureKeepVolumeStable() {
        var copy = log
        copy.history = [session(2), session(1), session(3)]
        let stalled = copy.progression(for: lift, deload: false)
        #expect(stalled.message?.contains("recovery") == true)
        #expect(stalled.targets.count == lift.sets)
        var failed = session(4, weight: 32.5)
        failed.sets[lift.id]?[0] = WorkingSet(reps: lift.low - 1, weight: 32.5)
        copy.history.append(failed)
        #expect(copy.progression(for: lift, deload: false).targets.allSatisfy { $0.weight == 30 && $0.reps == lift.low })
    }
}
