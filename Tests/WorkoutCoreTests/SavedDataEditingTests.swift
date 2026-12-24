import Foundation
import Testing
@testable import WorkoutCore

private func editableLog() throws -> (TrainingLog, WorkoutEntry, Exercise) {
    let lift = Exercise("Test Bench", 2, 8, 12, compound: true, muscles: [.chest])
    let plan = Program(name: "Saved Data", steps: [.init(name: "Upper", focus: "Strength", exercises: [lift])])
    var log = TrainingLog(program: plan)
    try log.reconcileExerciseCatalog()
    let start = Date.now.addingTimeInterval(-2 * 86400)
    var workout = WorkoutEntry(programID: log.program.id, step: 0, cycle: 0, started: start, session: log.program.steps[0])
    workout.completed = start.addingTimeInterval(3600)
    workout.record.touch(.now.addingTimeInterval(-60))
    let exercise = workout.session.exercises[0]
    workout.sets[exercise.id] = [.init(reps: 10, weight: 40), .init(reps: 10, weight: 40)]
    log.history = [workout]
    return (log, workout, exercise)
}
private func dataAction(_ name: String, _ arguments: [String: Any]) throws -> CoachAction {
    try #require(LocalCoachTools.decode(arguments.merging(["kind": name]) { _, value in value }))
}

@Test func historicalCorrectionsRecalculateVolumeRecordsProgressionAndWorkload() throws {
    var (log, workout, exercise) = try editableLog()
    let plan = try WorkoutFiles.json(log.program)
    let pointer = log.state.pointer
    let oldRecord = try #require(log.records().first?.estimatedMax)
    let first = try #require(workout.sets[exercise.id]?.first)
    let edited = WorkingSet(reps: 12, weight: 80, id: first.id)
    try workout.replaceSet(edited, exerciseID: exercise.id, replacing: first.id)
    try log.saveHistoricalWorkout(workout, expectedRevision: workout.record.updatedAt)
    #expect(log.visibleHistory.first?.volume == 1360)
    #expect(InsightsCalculator.volumePerWorkout(log.visibleHistory).first?.kg == 1360)
    #expect(InsightsCalculator.volumePerWeek(log.visibleHistory).first?.kg == 1360)
    #expect(log.records().first!.estimatedMax > oldRecord)
    #expect(log.progression(for: exercise, deload: false).previous.first?.weight == 80)
    #expect(RollingTrainingSummary(log: log, date: .now).workingSets == 2)
    #expect(try WorkoutFiles.json(log.program) == plan && log.state.pointer == pointer)
    let current = try #require(log.visibleHistory.first)
    #expect(throws: FileFormatError.self) { try log.saveHistoricalWorkout(workout, expectedRevision: workout.record.updatedAt) }
    #expect(current.sets[exercise.id]?.first?.id == first.id)
}

@Test func historicalDeletionRemovesAllAppDerivedResultsAndWinsCloudMerge() throws {
    var (log, workout, exercise) = try editableLog()
    let stale = log
    try log.deleteHistoricalWorkout(workout.id)
    #expect(log.visibleHistory.isEmpty && log.records().isEmpty)
    #expect(InsightsCalculator.volumePerWorkout(log.history).isEmpty)
    #expect(log.progression(for: exercise, deload: false).previous.isEmpty)
    #expect(RollingTrainingSummary(log: log, date: .now).workingSets == 0)
    #expect(log.history.first?.sets.isEmpty == true && log.history.first?.session.exercises.isEmpty == true)
    #expect(log.state.lastCompletedDate == nil && log.state.firstTrainingDate == nil)
    #expect(log.mergingCloud(stale).visibleHistory.isEmpty)
}

@Test func historicalSetAndExerciseAddRemoveRejectOrphansAndDuplicateIDs() throws {
    var (log, workout, exercise) = try editableLog()
    let before = log
    let set = WorkingSet(reps: 6, weight: 55)
    try workout.replaceSet(set, exerciseID: exercise.id)
    #expect(throws: FileFormatError.self) { try workout.replaceSet(set, exerciseID: exercise.id) }
    #expect(throws: FileFormatError.self) { try workout.replaceSet(.init(reps: 5, weight: 20), exerciseID: "missing") }
    try workout.deleteSet(set.id, exerciseID: exercise.id)
    try workout.deleteExercise(exercise.id)
    try log.saveHistoricalWorkout(workout, expectedRevision: workout.record.updatedAt)
    #expect(log.visibleHistory.first?.volume == 0 && log.records().isEmpty)
    var invalid = try #require(before.visibleHistory.first)
    invalid.sets["orphan"] = [.init(reps: 5, weight: 40)]
    #expect(throws: (any Error).self) { var copy = before; try copy.saveHistoricalWorkout(invalid, expectedRevision: invalid.record.updatedAt) }
}

@Test func nutrientCRUDConvertsUnitsAndRemovesRelatedAmounts() throws {
    var log = TrainingLog()
    try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
    var meal = NutritionEntry(date: .now, label: "Food", mode: .calories, directKcal: 400)
    meal.nutrientAmounts = ["calcium": 120]; log.saveNutrition(meal)
    try log.editNutrient("calcium", name: "Dietary Calcium", unit: "g")
    #expect(abs(log.nutritionEntries!.first!.nutrientAmounts!["calcium"]! - 0.12) < 0.000001)
    try log.editNutrient("calcium", name: "Calcium", unit: "mcg")
    #expect(abs(log.nutritionEntries!.first!.nutrientAmounts!["calcium"]! - 120000) < 0.01)
    try log.deleteNutrient("calcium")
    #expect(log.nutrientDefinitions?.isEmpty == true && log.nutritionEntries?.first?.nutrientAmounts?.isEmpty == true)
    #expect(log.nutritionEntries?.first?.kcal == 400)
    #expect(throws: FileFormatError.self) { try log.deleteNutrient("protein") }
    #expect(throws: FileFormatError.self) { try log.editNutrient("missing", name: "Missing", unit: "mg") }
}

@Test func exactMeasurementEditingPreservesIdentityAndOtherSameDayReadings() throws {
    var log = TrainingLog()
    log.logMetric(70, kind: .weight); log.logMetric(71, kind: .weight)
    let first = log.metrics[0]
    try log.editMeasurement(first.id, value: 72, kind: .weight, date: .now.addingTimeInterval(-86400))
    #expect(log.metrics.first(where: { $0.id == first.id })?.value == 72)
    #expect(log.metrics.last?.value == 71 && log.metrics.count == 2)
    #expect(throws: FileFormatError.self) { try log.editMeasurement(first.id, value: -1, kind: .weight, date: .now) }
}

@Test func coachSavedDataToolsExposeExactIDsAndExecuteAllHistoricalMutations() throws {
    var (log, workout, exercise) = try editableLog()
    let json = try LocalCoachTools.read(.init(kind: .getWorkoutData), from: log)
    let first = try #require(workout.sets[exercise.id]?.first)
    #expect(json.contains(first.id.uuidString) && json.contains("setID"))
    let base: [String: Any] = ["entryID": workout.id.uuidString, "exercise": exercise.id]
    let save = try dataAction("saveWorkoutLogSet", base.merging(["setID": first.id.uuidString, "reps": 15, "weightKg": 50]) { _, new in new })
    log = try save.applying(to: log).0
    #expect(log.visibleHistory[0].sets[exercise.id]?[0].reps == 15)
    let update = try dataAction("editWorkoutLog", ["entryID": workout.id.uuidString, "name": "Corrected Upper", "note": "Corrected", "deload": true])
    log = try update.applying(to: log).0
    #expect(log.visibleHistory[0].session.name == "Corrected Upper" && log.visibleHistory[0].isDeload)
    let remove = try dataAction("deleteWorkoutLogSet", base.merging(["setID": first.id.uuidString]) { _, new in new })
    log = try remove.applying(to: log).0
    #expect(log.visibleHistory[0].setCount == 1)
    let add = try dataAction("addWorkoutLogExercise", ["entryID": workout.id.uuidString, "name": "New Historical Row", "muscles": ["Back"]])
    log = try add.applying(to: log).0
    #expect(log.visibleHistory[0].session.exercises.count == 2 && log.hasValidExerciseRelationships)
    let delete = try dataAction("deleteWorkoutLog", ["entryID": workout.id.uuidString])
    log = try delete.applying(to: log).0
    #expect(log.visibleHistory.isEmpty)
}

@Test func staleHistoricalActionsAndNutrientUnitChangesRequireFreshReview() throws {
    var (log, workout, exercise) = try editableLog()
    let action = try dataAction("saveWorkoutLogSet", ["entryID": workout.id.uuidString, "exercise": exercise.id, "reps": 5])
    let text = "```myworkout-tools\n{\"actions\":[" + String(decoding: try JSONEncoder().encode(action), as: UTF8.self) + "]}\n```"
    var message = CoachMessage(role: .assistant, text: text)
    message.captureActionContext(in: log, day: DayKey.string(from: .now))
    try message.validateActionContext([action], in: log, now: .now)
    let before = log; log = try action.applying(to: log).0
    #expect(throws: FileFormatError.self) { try message.validateActionContext([action], in: log, now: .now) }
    message.advanceActionContext(from: before, to: log)
    try message.validateActionContext([action], in: log, now: .now)
    try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
    var nutritionMessage = CoachMessage(role: .assistant, text: "Prepared")
    nutritionMessage.captureActionContext(in: log, day: DayKey.string(from: .now))
    try log.editNutrient("calcium", name: "Calcium", unit: "g")
    #expect(throws: FileFormatError.self) { try nutritionMessage.validateActionContext([.init(kind: .logNutrition)], in: log, now: .now) }
}

@Test func libraryCRUDPreservesHistoricalIdentityAndSupportsReadding() throws {
    var (log, workout, exercise) = try editableLog()
    let id = try log.createLibraryExercise(name: "New Custom Curl", category: .isolation, muscles: [.biceps])
    #expect(log.availableExercises.contains(where: { $0.exerciseID == id }))
    try log.editLibraryExercise(id, name: "Renamed Curl", category: .isolation, muscles: [.biceps])
    #expect(log.definition(matching: "New Custom Curl")?.id == id)
    try log.deleteLibraryExercise(id)
    #expect(!log.availableExercises.contains(where: { $0.exerciseID == id }))
    #expect(try log.createLibraryExercise(name: "Renamed Curl", category: .isolation, muscles: [.biceps]) == id)
    try log.deleteLibraryExercise(exercise.exerciseID)
    try log.reconcileExerciseCatalog()
    #expect(log.history[0].session.exercises[0].exerciseID == exercise.exerciseID && log.hasValidExerciseRelationships)
    #expect(log.history[0].session.name == workout.session.name)
    var read = CoachAction(kind: .getWorkoutData)
    read.exercises = [exercise.exerciseID.uuidString]
    #expect(try LocalCoachTools.read(read, from: log).contains(workout.id.uuidString))
}

@Test func coachPhotoAndSavedDataRoutesAndNutrientToolsHaveExecutableContracts() throws {
    #expect(CoachNavigation.command("Open food photo")?.screen == .foodPhoto)
    #expect(CoachNavigation.command("Open manage nutrients")?.screen == .nutrients)
    #expect(CoachNavigation.command("Open manage saved data")?.screen == .savedData)
    var log = TrainingLog()
    log = try dataAction("addNutrient", ["name": "Calcium", "nutrientID": "calcium", "nutrientUnit": "mg"]).applying(to: log).0
    log = try dataAction("editNutrient", ["nutrientID": "calcium", "name": "Calcium Intake"]).applying(to: log).0
    #expect(log.nutrientDefinitions?.first?.name == "Calcium Intake")
    log = try dataAction("deleteNutrient", ["nutrientID": "calcium"]).applying(to: log).0
    #expect(log.nutrientDefinitions?.isEmpty == true)
    #expect(LocalCoachTools.decode(["kind": "deleteWorkoutLogSet", "entryID": UUID().uuidString, "exercise": "X"]) == nil)
    var workspace = CoachWorkspace(); workspace.newConversation()
    let id = try #require(workspace.selectedID)
    try workspace.renameConversation(id, title: "Food Diary")
    #expect(workspace.current?.title == "Food Diary")
    #expect(throws: FileFormatError.self) { try workspace.renameConversation(id, title: " ") }
}

@Test func savedWorkoutReadsCanTargetOlderLogsAndPageExactSetIDs() throws {
    var (log, workout, exercise) = try editableLog()
    workout.sets[exercise.id] = (0..<65).map { _ in WorkingSet(reps: 5, weight: 30) }
    log.history = [workout]
    let first = try dataAction("getWorkoutData", ["entryID": workout.id.uuidString])
    let page = try #require(JSONSerialization.jsonObject(with: Data(try LocalCoachTools.read(first, from: log).utf8)) as? [String: Any])
    let sessions = try #require(page["latestSessions"] as? [[String: Any]])
    let exercises = try #require(sessions[0]["exercises"] as? [[String: Any]])
    #expect(exercises[0]["nextSetPosition"] as? Int == 61)
    #expect((exercises[0]["sets"] as? [[String: Any]])?.count == 60)
    let second = try dataAction("getWorkoutData", ["entryID": workout.id.uuidString, "position": 61])
    let json = try LocalCoachTools.read(second, from: log)
    #expect(json.contains(workout.sets[exercise.id]![64].id.uuidString))
}

@Test func workoutHistoryOffsetPagesAllEntriesAndHonorsFilters() throws {
    var (log, workout, _) = try editableLog()
    var entries: [WorkoutEntry] = []
    for index in 0..<23 {
        var entry = workout
        entry.record.id = UUID()
        entry.started = workout.started.addingTimeInterval(Double(index * 86_400))
        entry.session.name = index == 22 ? "Filtered Workout" : "Workout \(index)"
        entries.append(entry)
    }
    log.history = entries
    func read(_ args: [String: Any]) throws -> [String: Any] {
        let action = try dataAction("getWorkoutData", args)
        return try #require(JSONSerialization.jsonObject(with: Data(try LocalCoachTools.read(action, from: log).utf8)) as? [String: Any])
    }
    let first = try read(["historyOffset": 0])
    #expect(first["historyPageOnly"] as? Bool == true)
    #expect(first["plans"] == nil && first["unfinishedSessions"] == nil)
    #expect((first["latestSessions"] as? [[String: Any]])?.count == 10)
    #expect(first["nextHistoryOffset"] as? Int == 10)
    let second = try read(["historyOffset": 10])
    #expect((second["latestSessions"] as? [[String: Any]])?.count == 10)
    #expect(second["nextHistoryOffset"] as? Int == 20)
    let third = try read(["historyOffset": 20])
    #expect((third["latestSessions"] as? [[String: Any]])?.count == 3)
    #expect(third["nextHistoryOffset"] is NSNull)
    #expect((try read(["historyOffset": 23])["latestSessions"] as? [[String: Any]])?.isEmpty == true)
    let filtered = try read(["historyOffset": 0, "workouts": ["Filtered Workout"]])
    #expect((filtered["latestSessions"] as? [[String: Any]])?.count == 1)
    #expect(filtered["nextHistoryOffset"] is NSNull)
}

@Test func workoutHistoryPageShrinksToFitAndKeepsContinuation() throws {
    var (log, workout, exercise) = try editableLog()
    var entries: [WorkoutEntry] = []
    for index in 0..<10 {
        var entry = workout
        entry.record.id = UUID()
        entry.started = workout.started.addingTimeInterval(Double(index * 86_400))
        for liftIndex in 0..<20 {
            var lift = exercise
            lift.record.id = UUID()
            lift.name = "Exercise \(liftIndex) " + String(repeating: "X", count: 220)
            entry.session.exercises.append(lift)
            entry.sets[lift.id] = (0..<60).map { _ in WorkingSet(reps: 8, weight: 40) }
        }
        entry.session.name = "Large \(index)"
        entry.sets[exercise.id] = (0..<10).map { _ in WorkingSet(reps: 8, weight: 40) }
        entries.append(entry)
    }
    log.history = entries
    let action = try dataAction("getWorkoutData", ["historyOffset": 0])
    let json = try LocalCoachTools.read(action, from: log)
    #expect(json.utf8.count <= 85_000)
    let body = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    let page = try #require(body["latestSessions"] as? [[String: Any]])
    #expect(page.count > 0 && page.count < 10)
    #expect(body["nextHistoryOffset"] as? Int == page.count)
}

@Test func oversizedWorkoutExposesExerciseAndSetContinuations() throws {
    var (log, workout, exercise) = try editableLog()
    workout.session.exercises = []
    workout.sets = [:]
    for index in 0..<45 {
        var lift = exercise
        lift.record.id = UUID()
        lift.name = "Movement \(index)"
        workout.session.exercises.append(lift)
        workout.sets[lift.id] = (0..<100).map { _ in WorkingSet(reps: 8, weight: 40) }
    }
    log.history = [workout]
    func read(_ arguments: [String: Any]) throws -> [String: Any] {
        let action = try dataAction("getWorkoutData", arguments)
        let json = try LocalCoachTools.read(action, from: log)
        #expect(json.utf8.count <= 85_000)
        return try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }
    let first = try read(["historyOffset": 0, "entryID": workout.id.uuidString])
    let firstEntry = try #require((first["latestSessions"] as? [[String: Any]])?.first)
    #expect(firstEntry["matchingExercises"] as? Int == 45)
    #expect(firstEntry["nextExercisePosition"] is Int)
    var seen: [String] = []
    for index in 1...45 {
        let page = try read(["entryID": workout.id.uuidString, "historyOffset": 0, "exercisePosition": index])
        let entry = try #require((page["latestSessions"] as? [[String: Any]])?.first)
        let lift = try #require((entry["exercises"] as? [[String: Any]])?.first)
        seen.append(try #require(lift["name"] as? String))
        #expect(lift["matchingSets"] as? Int == 100)
        let next = try #require(lift["nextSetPosition"] as? Int)
        let continuation = try read(["entryID": workout.id.uuidString, "historyOffset": 0, "exercisePosition": index, "position": next])
        let nextEntry = try #require((continuation["latestSessions"] as? [[String: Any]])?.first)
        let nextLift = try #require((nextEntry["exercises"] as? [[String: Any]])?.first)
        #expect((lift["sets"] as? [[String: Any]])!.count + (nextLift["sets"] as? [[String: Any]])!.count == 100)
    }
    #expect(Set(seen).count == 45)
}

@Test func coachPagesPlansAndUnfinishedWorkoutsIndependently() throws {
    var (log, workout, exercise) = try editableLog()
    let programIndex = try #require(log.programs.firstIndex { $0.id == log.selectedProgramID })
    var steps: [TrainingSession] = []
    for index in 0..<31 {
        var session = workout.session
        session.record.id = UUID()
        session.name = "Plan \(index)"
        if index == 0 {
            session.exercises = (0..<26).map { item in
                var lift = exercise
                lift.record.id = UUID()
                lift.name = "Plan movement \(item)"
                return lift
            }
        }
        steps.append(session)
    }
    log.programs[programIndex].steps = steps
    log.active = nil
    log.suspendedWorkouts = (0..<25).map { index in
        var entry = WorkoutEntry(programID: UUID(), step: 0, cycle: 0, started: workout.started.addingTimeInterval(Double(index)), session: workout.session)
        entry.sets = workout.sets
        return entry
    }
    func read(_ args: [String: Any]) throws -> [String: Any] {
        let action = try dataAction("getWorkoutData", args)
        let json = try LocalCoachTools.read(action, from: log)
        #expect(json.utf8.count <= 85_000)
        return try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }
    let first = try read(["planOffset": 0])
    let firstGroups = try #require(first["plans"] as? [[String: Any]])
    let firstSteps = try #require(firstGroups.first?["workouts"] as? [[String: Any]])
    #expect(first["matchingPlanWorkouts"] as? Int == 31)
    #expect(firstSteps.count == 24)
    #expect(first["nextPlanOffset"] as? Int == 24)
    #expect(first["latestSessions"] == nil && first["unfinishedSessions"] == nil)
    let second = try read(["planOffset": 24])
    let secondGroups = try #require(second["plans"] as? [[String: Any]])
    #expect((secondGroups.first?["workouts"] as? [[String: Any]])?.count == 7)
    #expect(second["nextPlanOffset"] is NSNull)
    let selected = try read(["planOffset": 0, "workouts": [steps[0].id.uuidString], "exercisePosition": 21])
    let selectedGroups = try #require(selected["plans"] as? [[String: Any]])
    let selectedStep = try #require((selectedGroups.first?["workouts"] as? [[String: Any]])?.first)
    #expect((selectedStep["exercises"] as? [[String: Any]])?.first?["name"] as? String == "Plan movement 20")
    #expect(selectedStep["nextExercisePosition"] as? Int == 22)

    let unfinished = try read(["unfinishedOffset": 0])
    #expect(unfinished["matchingUnfinishedSessions"] as? Int == 25)
    #expect((unfinished["unfinishedSessions"] as? [[String: Any]])?.count == 20)
    #expect(unfinished["nextUnfinishedOffset"] as? Int == 20)
    #expect(unfinished["plans"] == nil && unfinished["latestSessions"] == nil)
    let last = try read(["unfinishedOffset": 20])
    #expect((last["unfinishedSessions"] as? [[String: Any]])?.count == 5)
    #expect(last["nextUnfinishedOffset"] is NSNull)
    #expect(throws: FileFormatError.self) { _ = try read(["unfinishedOffset": -1]) }
    #expect(throws: FileFormatError.self) { _ = try read(["unfinishedOffset": 0, "planOffset": 0]) }
}

@Test func correctingRecordedMovementAndWarmupsRecalculatesMusclesAndRecords() throws {
    var (log, workout, exercise) = try editableLog()
    let rowID = try log.createLibraryExercise(name: "Actual Row", category: .compound, muscles: [.back])
    let change = try dataAction("editWorkoutLogExercise", ["entryID": workout.id.uuidString, "exercise": exercise.id, "replacement": rowID.uuidString])
    log = try change.applying(to: log).0
    let actual = try #require(log.visibleHistory[0].session.exercises.first)
    #expect(actual.exerciseID == rowID && actual.muscles == [.back])
    #expect(log.progression(for: exercise, deload: false).previous.isEmpty)
    #expect(log.records().allSatisfy { $0.exercise == "Actual Row" })
    let first = try #require(log.visibleHistory[0].sets[exercise.id]?.first)
    let warmup = try dataAction("saveWorkoutLogSet", ["entryID": workout.id.uuidString, "exercise": exercise.id, "setID": first.id.uuidString, "warmup": true])
    log = try warmup.applying(to: log).0
    #expect(log.visibleHistory[0].setCount == 1 && log.visibleHistory[0].volume == 400)
}
