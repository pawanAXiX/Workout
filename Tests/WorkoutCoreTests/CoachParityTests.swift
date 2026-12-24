import Foundation
import Testing
@testable import WorkoutCore

private func parityAction(_ kind: String, _ arguments: [String: Any] = [:]) throws -> CoachAction {
    try #require(LocalCoachTools.decode(arguments.merging(["kind": kind]) { _, value in value }))
}
private func parityObject(_ json: String) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
}
private func parityLog() -> TrainingLog {
    var plan = Program(name: "Parity", steps: [TrainingSession(name: "Upper", focus: "Strength", exercises: [
        Exercise("Barbell Bench Press", 3, 8, 12, compound: true, muscles: [.chest, .triceps]),
        Exercise("Seated Cable Row", 3, 8, 12, compound: true, muscles: [.back, .biceps]),
        Exercise("Custom movement", 3, 8, 12, muscles: [.chest])
    ])])
    plan.closedDays = []
    return TrainingLog(program: plan)
}
private let parityDate = DayKey.date(from: "2026-11-27")!

@Test func newManualCapabilitiesHaveStrictRegisteredExecutableContracts() throws {
    // Explicit capabilities prevent a new registry-count-only test from hiding the old gaps.
    let expected: [String: Set<String>] = [
        "saveEquipmentProfile": ["name", "entryID", "label", "equipment"],
        "selectEquipmentProfile": ["name", "entryID", "enabled"],
        "deleteEquipmentProfile": ["name", "entryID"],
        "getExerciseAlternatives": ["exercise", "label", "enabled", "position"],
        "getSessionEquipment": [],
        "setSuperset": ["exercise", "partner", "enabled", "permanent"],
        "shareWorkoutSummary": ["entryID"]
    ]
    let tools = try #require(parityObject(LocalCoachTools.listJSON)["tools"] as? [[String: Any]])
    #expect(tools.count == CoachActionKind.allCases.count)
    for (name, fields) in expected {
        let tool = try #require(tools.first { $0["name"] as? String == name })
        let schema = try #require(tool["inputSchema"] as? [String: Any])
        let properties = try #require(schema["properties"] as? [String: Any])
        #expect(Set(properties.keys) == fields)
        #expect(schema["additionalProperties"] as? Bool == false)
        #expect(LocalCoachTools.decode(["kind": name, "apiKey": "secret"]) == nil)
        #expect(LocalCoachTools.decode(["kind": name, "unexpected": true]) == nil)
    }
    #expect(LocalCoachTools.decode(["kind": "setSuperset", "partner": "Row"]) == nil)
    #expect(CoachActionKind.getExerciseAlternatives.isReadOnly)
    #expect(CoachActionKind.getSessionEquipment.isReadOnly)
    #expect(!CoachActionKind.shareWorkoutSummary.appliesToLog)
    #expect(CoachActionKind.setSuperset.usesWorkout)
}

@Test func coachEquipmentCRUDUsesSharedValidationAndPreservesProgramsAndHistory() throws {
    var log = parityLog()
    let plan = try WorkoutFiles.json(log.program)
    log = try parityAction("saveEquipmentProfile", ["name": "Home", "equipment": ["Dumbbells"]]).applying(to: log).0
    let id = try #require(log.selectedEquipmentProfile?.id)
    log = try parityAction("saveEquipmentProfile", ["entryID": id.uuidString, "name": "My home"]).applying(to: log).0
    #expect(log.selectedEquipmentProfile?.name == "My home")
    #expect(log.selectedEquipmentProfile?.equipment == [.dumbbells])
    log = try parityAction("saveEquipmentProfile", ["label": "My home", "equipment": ["Dumbbells", "Bodyweight"]]).applying(to: log).0
    #expect(log.equipmentProfiles.first?.id == id)
    log = try parityAction("selectEquipmentProfile", ["enabled": false]).applying(to: log).0
    #expect(log.selectedEquipmentProfile == nil)
    log = try parityAction("selectEquipmentProfile", ["name": "My home"]).applying(to: log).0
    #expect(log.selectedEquipmentProfile?.id == id)
    #expect(try WorkoutFiles.json(log.program) == plan && log.history.isEmpty)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(restored.selectedEquipmentProfile?.id == id && restored.isValid)
    log = try parityAction("deleteEquipmentProfile", ["entryID": id.uuidString]).applying(to: log).0
    #expect(log.equipmentProfiles.isEmpty && log.selectedEquipmentProfile == nil)
}

@Test func coachEquipmentRejectsInvalidConflictingAndMissingTargets() throws {
    var log = parityLog()
    try log.saveEquipmentProfile(EquipmentProfile(name: "Home", equipment: [.dumbbells]))
    let invalid: [(String, [String: Any])] = [
        ("saveEquipmentProfile", ["name": " home ", "equipment": ["Cables"]]),
        ("saveEquipmentProfile", ["name": "Empty", "equipment": []]),
        ("saveEquipmentProfile", ["name": "Duplicate", "equipment": ["Cables", "Cables"]]),
        ("saveEquipmentProfile", ["name": "Missing kit"]),
        ("selectEquipmentProfile", ["name": "Missing"]),
        ("selectEquipmentProfile", ["name": "Home", "enabled": false]),
        ("deleteEquipmentProfile", [:]),
        ("deleteEquipmentProfile", ["entryID": log.equipmentProfiles[0].id.uuidString, "name": "Wrong"])
    ]
    for (kind, args) in invalid {
        #expect(throws: FileFormatError.self) { try parityAction(kind, args).applying(to: log) }
    }
    #expect(log.equipmentProfiles.count == 1)
}

@Test func staleEquipmentActionsRejectExternalChangesAndAdvanceTheirOwnBaseline() throws {
    var log = parityLog()
    var message = CoachMessage(role: .assistant, text: "Prepared")
    message.captureActionContext(in: log, day: "2026-11-27")
    let action = try parityAction("saveEquipmentProfile", ["name": "Home", "equipment": ["Dumbbells"]])
    try message.validateActionContext([action], in: log, now: parityDate)
    let old = log
    log = try action.applying(to: log).0
    #expect(throws: FileFormatError.self) { try message.validateActionContext([action], in: log, now: parityDate) }
    message.advanceActionContext(from: old, to: log)
    let select = try parityAction("selectEquipmentProfile", ["name": "Home"])
    try message.validateActionContext([select], in: log, now: parityDate)
    let decoded = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(message))
    try decoded.validateActionContext([select], in: log, now: parityDate)
}

@Test func equipmentReadsUseTheSameCompatibilityRankingAndPaginationAsManualSwaps() throws {
    var log = parityLog()
    log.advance(on: parityDate)
    try log.saveEquipmentProfile(EquipmentProfile(name: "Home", equipment: [.dumbbells]))
    let lift = try #require(log.active?.session.exercises.first)
    let action = try parityAction("getExerciseAlternatives", ["exercise": lift.id])
    let data = try parityObject(LocalCoachTools.read(action, from: log))
    let values = try #require(data["alternatives"] as? [[String: Any]])
    let expected = ExerciseEquipment.alternatives(for: lift, in: log.availableExercises, profile: log.selectedEquipmentProfile)
    #expect(values.compactMap { $0["exerciseID"] as? String } == expected.prefix(30).map { $0.exerciseID.uuidString })
    #expect(values.contains { $0["name"] as? String == "Dumbbell Bench Press" && $0["canSwap"] as? Bool == true })
    let session = try parityObject(LocalCoachTools.read(.init(kind: .getSessionEquipment), from: log))
    let rows = try #require(session["exercises"] as? [[String: Any]])
    #expect(rows.contains { $0["compatibility"] as? String == "unknown" })
    #expect(rows.contains { $0["name"] as? String == lift.name && $0["compatibility"] as? String == "unavailable" })
    let emptyPage = try parityObject(LocalCoachTools.read(try parityAction("getExerciseAlternatives", ["exercise": lift.id, "position": 1000]), from: log))
    #expect((emptyPage["alternatives"] as? [[String: Any]])?.isEmpty == true)
    #expect(throws: FileFormatError.self) { try LocalCoachTools.read(try parityAction("getExerciseAlternatives", ["exercise": lift.id, "position": 0]), from: log) }
    log.record(.init(reps: 10, weight: 20), for: lift.id, at: parityDate)
    let locked = try parityObject(LocalCoachTools.read(action, from: log))
    #expect((locked["alternatives"] as? [[String: Any]])?.allSatisfy { $0["canSwap"] as? Bool == false } == true)
}

@Test func equipmentAndWorkloadReadersRespectSharing() throws {
    var log = parityLog()
    log.advance(on: parityDate)
    for field in ["program", "workouts"] {
        var privacy = CoachPrivacy()
        if field == "program" { privacy.program = false } else { privacy.workouts = false }
        log.coachPrivacy = privacy
        #expect(throws: FileFormatError.self) { try LocalCoachTools.read(.init(kind: .getSessionEquipment), from: log) }
        #expect(throws: FileFormatError.self) { try LocalCoachTools.read(try parityAction("getExerciseAlternatives", ["exercise": log.active!.session.exercises[0].id]), from: log) }
    }
    #expect(throws: FileFormatError.self) { try LocalCoachTools.read(.init(kind: .getInsights, insight: .muscleWorkload), from: log) }
    #expect(throws: FileFormatError.self) { try CoachAction(kind: .shareWorkoutSummary).summaryEntry(in: log) }
}

@Test func coachCanPairUnpairReadAndPersistSupersetsThroughNormalActionDispatch() throws {
    var log = parityLog()
    log.advance(on: parityDate)
    let lifts = log.active!.session.exercises
    let pair = try parityAction("setSuperset", ["exercise": lifts[0].exerciseID.uuidString, "partner": lifts[1].id, "permanent": true])
    log = try pair.applying(to: log).0
    let group = try #require(log.active?.session.exercises[0].supersetID)
    #expect(log.program.steps[0].exercises[0].supersetID == group)
    let active = try LocalCoachTools.read(.init(kind: .getWorkoutData), from: log)
    #expect(active.contains(group.uuidString) && active.contains("partnerPlacementID"))
    let equipment = try LocalCoachTools.read(.init(kind: .getSessionEquipment), from: log)
    #expect(equipment.contains(group.uuidString))
    let saved = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(saved.active?.session.exercises[0].supersetID == group && saved.isValid)
    log = try parityAction("setSuperset", ["exercise": lifts[0].id, "enabled": false, "permanent": true]).applying(to: log).0
    #expect(log.active?.session.exercises.allSatisfy { $0.supersetID == nil } == true)
    #expect(log.program.steps[0].exercises.allSatisfy { $0.supersetID == nil })
    log = try parityAction("setSuperset", ["exercise": lifts[0].id, "partner": lifts[1].id]).applying(to: log).0
    let sessionOnlyGroup = try #require(log.active?.session.exercises[0].supersetID)
    #expect(log.program.steps[0].exercises[0].supersetID == nil)
    #expect(try LocalCoachTools.read(.init(kind: .getWorkoutData), from: log).contains(sessionOnlyGroup.uuidString))
    log.record(.init(reps: 8, weight: 20), for: lifts[0].id, at: parityDate)
    #expect(log.restDeadline == nil && log.active?.recommendedNextExercise?.id == lifts[1].id)
    #expect(throws: FileFormatError.self) { try pair.applying(to: log) }
}

@Test func invalidSupersetRequestsAndStaleDraftsCannotRegroupLoggedExercises() throws {
    var log = parityLog()
    log.advance(on: parityDate)
    let lifts = log.active!.session.exercises
    let bad: [[String: Any]] = [
        ["exercise": lifts[0].id], ["exercise": lifts[0].id, "partner": lifts[0].id],
        ["exercise": lifts[0].id, "partner": "Missing"],
        ["exercise": lifts[0].id, "partner": lifts[1].id, "enabled": false]
    ]
    for args in bad { #expect(throws: FileFormatError.self) { try parityAction("setSuperset", args).applying(to: log) } }
    let action = try parityAction("setSuperset", ["exercise": lifts[0].id, "partner": lifts[1].id])
    var message = CoachMessage(role: .assistant, text: "Prepared")
    message.captureActionContext(in: log, day: "2026-11-27")
    log.record(.init(reps: 8, weight: 20), for: lifts[1].id, at: parityDate)
    #expect(throws: FileFormatError.self) { try message.validateActionContext([action], in: log, now: parityDate) }
    var other = parityLog(); other.advance(on: parityDate)
    #expect(throws: FileFormatError.self) { try message.validateActionContext([action], in: other, now: parityDate) }
}

@Test func workloadToolExactlyMatchesTheUIAcrossProgramsAndLocalDays() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
    let now = calendar.date(from: .init(year: 2026, month: 11, day: 27, hour: 12))!
    var log = parityLog()
    var another = log.program.copy(named: "Another")
    another.closedDays = []
    log.saveProgram(another)
    for (index, days) in [0, 6, 7, 13, 14, -1].enumerated() {
        let program = index % 2 == 0 ? log.program : another
        let session = program.steps[0]
        let start = calendar.date(byAdding: .day, value: -days, to: now)!.addingTimeInterval(-3600)
        var entry = WorkoutEntry(programID: program.id, step: 0, cycle: index, started: start, session: session)
        entry.completed = start.addingTimeInterval(60)
        entry.sets[session.exercises[0].id] = [.init(reps: 10, weight: 20), .init(reps: 5, weight: 10, isWarmup: true)]
        log.history.append(entry)
    }
    let action = CoachAction(kind: .getInsights, insight: .muscleWorkload)
    let value = try parityObject(CoachInsights.read(action, log: log, now: now, calendar: calendar))
    let expected = RollingTrainingSummary(log: log, date: now, calendar: calendar)
    #expect(value["workingSets"] as? Int == expected.workingSets && expected.workingSets == 2)
    #expect(value["previousWorkingSets"] as? Int == expected.previousWorkingSets && expected.previousWorkingSets == 2)
    #expect(value["workouts"] as? Int == expected.workouts)
    let rows = try #require(value["muscles"] as? [[String: Any]])
    for muscle in expected.muscles { #expect(rows.first { $0["muscle"] as? String == muscle.muscle.rawValue }?["sets"] as? Int == muscle.sets) }
    #expect(throws: FileFormatError.self) { try CoachAction(kind: .getInsights, fromDay: "2026-11-20", insight: .muscleWorkload).workloadEnd(now: now, calendar: calendar) }
    #expect(throws: FileFormatError.self) { try CoachAction(kind: .getInsights, day: "2026-11-28", insight: .muscleWorkload).workloadEnd(now: now, calendar: calendar) }
    let yesterday = try CoachAction(kind: .getInsights, day: "2026-11-26", insight: .muscleWorkload).workloadEnd(now: now, calendar: calendar)
    #expect(calendar.component(.hour, from: yesterday) == 23)
}

@Test func visibleNavigationLabelsAndNewDestinationsResolveWithoutAProvider() {
    let routes: [String: CoachScreen] = ["Open Program": .cycle, "Open Progress": .insights,
        "Open edit program": .programEditor, "Open equipment settings": .equipmentProfiles,
        "Open session equipment": .sessionEquipment, "Open supersets": .superset,
        "Open provider settings": .providerManagement, "Open Insights": .insights, "Open Cycle": .cycle,
        "Open Profile & Settings": .profile, "Open Accounts & sync": .connections,
        "Open Nutrition preferences": .calorieTarget, "Open Measurement trends": .bodyTrends,
        "Open Video Guides": .workoutVideos, "Open AI Coach provider": .providerManagement]
    for (text, screen) in routes { #expect(CoachNavigation.command(text)?.screen == screen) }
    #expect(CoachNavigation.command("Open muscle workload")?.insight == .muscleWorkload)
}

@Test func reviewedTimerActionsRejectOutsideChangesAndAllowChangesFromTheSameReply() throws {
    var log = parityLog()
    log.advance(on: parityDate)
    log.restDeadline = parityDate.addingTimeInterval(90)
    let adjust = CoachAction(kind: .adjustRest, seconds: 15)
    let stop = CoachAction(kind: .stopRest)
    var message = CoachMessage(role: .assistant, text: "Adjust and stop the timer.")
    message.captureActionContext(in: log, day: "2026-11-27")
    try message.validateActionContext([adjust], in: log, now: parityDate)

    let updated = try adjust.applying(to: log, now: parityDate).0
    #expect(throws: FileFormatError.self) {
        try message.validateActionContext([stop], in: updated, now: parityDate)
    }
    message.advanceActionContext(from: log, to: updated)
    try message.validateActionContext([stop], in: updated, now: parityDate)

    var stopped = updated
    stopped.stopRest()
    message.captureActionContext(in: stopped, day: "2026-11-27")
    #expect(throws: FileFormatError.self) {
        try message.validateActionContext([stop], in: updated, now: parityDate)
    }
}

@Test func summarySharingSelectsExactWorkoutsAndReusesTheManualText() throws {
    var log = parityLog()
    log.advance(on: parityDate)
    let entry = try #require(log.active)
    let action = try parityAction("shareWorkoutSummary")
    #expect(try action.summaryEntry(in: log).id == entry.id)
    let summary = WorkoutRecap.shareText(entry: entry, log: log, now: parityDate)
    #expect(summary.contains(entry.session.name) && summary.contains("0 working sets"))
    #expect(try parityAction("shareWorkoutSummary", ["entryID": entry.id.uuidString]).summaryEntry(in: log).id == entry.id)
    #expect(throws: FileFormatError.self) { try parityAction("shareWorkoutSummary", ["entryID": UUID().uuidString]).summaryEntry(in: log) }
}

@Test func groupedEquipmentChangesAreAtomicAndCannotLeavePartialProfiles() throws {
    var log = parityLog()
    let text = """
    ```myworkout-tools
    {"actions":[{"kind":"saveEquipmentProfile","name":"Home","equipment":["Dumbbells"]},{"kind":"selectEquipmentProfile","name":"Missing"}]}
    ```
    """
    var message = CoachMessage(role: .assistant, text: text)
    message.captureActionContext(in: log, day: "2026-11-27")
    let sequence = try #require(message.pendingActionSequence)
    #expect(throws: FileFormatError.self) { try sequence.applying(to: log, from: message, now: parityDate) }
    #expect(log.equipmentProfiles.isEmpty)
    let successfulText = text.replacingOccurrences(of: "\"Missing\"", with: "\"Home\"")
    var success = CoachMessage(role: .assistant, text: successfulText)
    success.captureActionContext(in: log, day: "2026-11-27")
    let successfulSequence = try #require(success.pendingActionSequence)
    log = try successfulSequence.applying(to: log, from: success, now: parityDate).log
    #expect(log.isValid && log.selectedEquipmentProfile?.name == "Home")
}
