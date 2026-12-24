import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WorkoutCore

private let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
    return calendar
}()
private let sunday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: sunday)! }
private func complete(_ log: inout TrainingLog, offset: Int) {
    log.advance(on: day(offset), calendar: calendar)
    guard let lift = log.active?.session.exercises.first else { return }
    log.record(.init(reps: 8, weight: 20), for: lift.id, at: day(offset))
    log.finish(on: day(offset), calendar: calendar)
}

@Test func pdfFourWeekProjection() {
    let expected: [ProjectedDay] = [
        .step(0), .step(1), .step(2), .step(3), .step(4), .step(5), .closed,
        .step(6), .step(7), .step(0), .step(1), .step(2), .step(3), .closed,
        .step(5), .step(6), .step(7), .step(0), .step(1), .step(2), .closed,
        .step(3), .step(4), .step(5), .step(6), .step(7), .step(0), .closed
    ]
    var log = TrainingLog()
    #expect(log.project(from: sunday, calendar: calendar).map(\.kind) == expected)
    for (index, kind) in expected.enumerated() {
        log.reconcile(on: day(index), calendar: calendar)
        if case let .step(step) = kind { #expect(log.nextStep == step) }
        complete(&log, offset: index)
    }
    #expect(log.state.cycleCount == 3)
    #expect(log.history.filter { $0.session.isRest }.count == 2)
}

@Test func recoveryAndMissedDays() {
    var log = TrainingLog()
    log.extraRest(on: day(0), calendar: calendar)
    #expect(!log.canAdvance(on: day(0), calendar: calendar))
    #expect(log.canAdvance(on: day(1), calendar: calendar))
    #expect(log.nextStep == 0)
    for offset in [1, 2, 3, 5] { complete(&log, offset: offset) }
    #expect(log.scheduledStep(on: day(7), calendar: calendar) == 5)
    var program = log.program
    program.skipRestAfterClosedDay = false
    log.saveProgram(program)
    #expect(log.scheduledStep(on: day(7), calendar: calendar) == 4)
    #expect(log.scheduledStep(on: day(8), calendar: calendar) == 5)
    #expect(log.hasLongGap(on: day(20), calendar: calendar))
}

@Test func snapshotsProgressionAndWarmups() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let exercise = try #require(log.active?.session.exercises[1])
    log.record(.init(reps: 8, weight: 10, isWarmup: true), for: exercise.id, at: sunday)
    #expect(log.active?.setCount == 0)
    for _ in 0..<exercise.sets {
        log.record(.init(reps: exercise.high, weight: 20, rir: 2), for: exercise.id, at: sunday)
    }
    log.finish(on: sunday, calendar: calendar)
    #expect(log.history.first?.volume == 600)
    let samePlacement = log.program.steps[0].exercises[1]
    let samePlacementSuggestion = log.progression(for: samePlacement, deload: false)
    #expect(samePlacementSuggestion.previous.count == 3)
    #expect(samePlacementSuggestion.targets.first?.weight == 20)
    let differentPlacement = log.program.steps[5].exercises[1]
    let differentPlacementSuggestion = log.progression(for: differentPlacement, deload: false)
    #expect(differentPlacement.exerciseID == samePlacement.exerciseID)
    #expect(differentPlacementSuggestion.previous.count == 3)
    #expect(differentPlacementSuggestion.targets.first?.weight == 20)
    #expect(log.progression(for: exercise, deload: false).targets.first?.weight == 20)
    #expect(log.records().count == 1)
    var edited = log.program
    edited.steps[0].exercises[1].name = "Different exercise"
    log.saveProgram(edited)
    #expect(log.history[0].session.exercises[1].name == "Incline Dumbbell Press")
    log.startDeload(on: day(1), calendar: calendar)
    log.advance(on: day(1), calendar: calendar)
    #expect(log.active?.isDeload == true)
    #expect(log.active?.session.exercises.first?.sets == 2)
    let data = try JSONEncoder().encode(log)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: data)
    #expect(restored.isValid)
}

@Test func swapAndProgramReorder() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    log.advance(on: day(1), calendar: calendar)
    let before = try #require(log.active)
    let lift = try #require(before.session.exercises.first)
    let replacement = Exercise("Pull-Up", 3, 6, 10, compound: true)
    log.swap(lift.id, with: replacement, permanently: true)
    #expect(log.active?.session.exercises.first?.name == "Pull-Up")
    #expect(log.program.steps[1].exercises.first?.keys.contains(Exercise.key(lift.name)) == true)
    var edited = log.program
    edited.steps.swapAt(1, 3)
    log.saveProgram(edited)
    #expect(log.nextStep == 3)
    #expect(log.active?.session.id == before.session.id)
    log.record(.init(reps: 8, weight: nil, rir: 2), for: lift.id, at: day(1))
    log.finish(on: day(1), calendar: calendar)
    #expect(log.nextStep == 4)
}

@Test func freshDeviceAdoptsCloudProgress() {
    var existing = TrainingLog()
    complete(&existing, offset: 0)
    complete(&existing, offset: 1)
    let fresh = TrainingLog()
    let remote = fresh.mergingCloud(existing)
    #expect(remote.nextStep == 2)
    #expect(remote.history.count == 2)
    #expect(remote.program.steps[2].id == existing.program.steps[2].id)
    #expect(remote.isValid)
}

@Test func legacyUpgradeKeepsLogsAndDraft() throws {
    let workout = UUID()
    let draft = UUID()
    let payload: [String: Any] = [
        "history": [["id": workout.uuidString, "step": 0, "started": sunday.timeIntervalSinceReferenceDate,
                    "sets": ["Flat Barbell Bench Press": [["reps": 8, "weight": 22.5]]]]],
        "active": ["id": draft.uuidString, "step": 1, "started": day(1).timeIntervalSinceReferenceDate,
                   "sets": ["Lat Pulldown": [["reps": 10, "weight": 25]]]],
        "restDeadline": day(1).addingTimeInterval(150).timeIntervalSinceReferenceDate
    ]
    let upgraded = try TrainingLog.migrate(JSONSerialization.data(withJSONObject: payload), calendar: calendar)
    #expect(upgraded.history.first?.id == workout)
    #expect(upgraded.history.first?.setCount == 1)
    #expect(upgraded.active?.id == draft)
    #expect(upgraded.active?.setCount == 1)
    #expect(upgraded.nextStep == 1)
    #expect(upgraded.isValid)
}

@Test func consecutiveRestStepsAndRemovedDraftStep() throws {
    var program = Program(name: "Custom", steps: [
        TrainingPlan.sessions[0],
        TrainingSession(name: "First rest", focus: "Recovery", exercises: []),
        TrainingSession(name: "Second rest", focus: "Recovery", exercises: []),
        TrainingPlan.sessions[1],
    ])
    program.closedDays = []
    var log = TrainingLog(program: program)
    complete(&log, offset: 0)
    log.reconcile(on: day(3), calendar: calendar)
    #expect(log.nextStep == 3)
    #expect(log.history.filter { $0.session.isRest }.count == 2)
    log.advance(on: day(3), calendar: calendar)
    let lift = try #require(log.active?.session.exercises.first)
    program.steps.removeLast()
    log.saveProgram(program)
    let before = log.nextStep
    log.record(.init(reps: 8, weight: 15), for: lift.id, at: day(3))
    log.finish(on: day(3), calendar: calendar)
    #expect(log.nextStep == before)
    #expect(log.state.cycleCount == 0)
    #expect(log.history.last?.session.name == "Pull A")
}

@Test func bodyMetricsAndBackupRoundTrip() throws {
    var log = TrainingLog()
    log.logMetric(80.2, kind: .weight, on: sunday)
    log.logMetric(90.1, kind: .waist, on: sunday)
    log.logMetric(18, kind: .bodyFat, on: sunday)
    log.logMetric(125, kind: .bodyFat, on: sunday)
    #expect(log.metrics.count == 3)
    log.removeMetric(log.metrics[0].id)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(log))
    #expect(restored.isValid)
    #expect(restored.metrics.first?.record.isDeleted == true)
    #expect(restored.metrics.last?.value == 18)
}

@Test func v3SeedMatchesChangedPrescriptions() throws {
    let program = Program.builtIn
    #expect(program.planRevision == 3)
    #expect(program.steps.flatMap(\.exercises).count == 41)
    #expect(program.steps.map(\.setCount) == [16, 13, 18, 15, 0, 14, 16, 17])
    let row = try #require(program.steps[1].exercises.first { $0.name == "Seated Cable Row" })
    #expect(row.sets == 2 && row.low == 10 && row.high == 12)
    #expect(program.steps[3].exercises.filter {
        ["Preacher Curl Machine", "Close-Grip Bench Press", "Rope Triceps Pushdown"].contains($0.name)
    }.allSatisfy { $0.sets == 2 })
    #expect(!program.steps[5].exercises.contains { $0.name == "Reverse Pec Deck" })
    #expect(program.steps[6].exercises.contains { $0.name == "Reverse Pec Deck" && $0.sets == 3 })
    let rdl = try #require(program.steps[7].exercises.first)
    #expect(rdl.name == "Romanian Deadlift" && rdl.target == "3 × 8–10")
}

@Test func v3UpgradePreservesExistingDraftHistoryAndCustomizations() throws {
    var oldPlan = Program.builtIn
    oldPlan.steps = TrainingPlan.previousSessions
    oldPlan.planRevision = nil
    oldPlan.steps[3].exercises[1].sets = 4
    oldPlan.closedDays = [4, 7]
    let custom = oldPlan.copy(named: "My own program")
    var log = TrainingLog(program: oldPlan)
    log.saveProgram(custom)
    complete(&log, offset: 0)
    log.advance(on: day(1), calendar: calendar)
    let archived = try #require(log.active)
    let data = try JSONEncoder().encode(log)
    log = try JSONDecoder().decode(TrainingLog.self, from: data)
    let migrated = log.updateBuiltInPlan(on: day(1))
    let repeated = log.updateBuiltInPlan(on: day(1))
    #expect(migrated)
    #expect(!repeated)
    #expect(log.program.steps[1].exercises[2].sets == 2)
    #expect(log.active?.session.exercises[2].sets == 3)
    #expect(log.active?.id == archived.id)
    #expect(log.history.count == 1)
    #expect(log.nextStep == 1)
    #expect(log.program.steps[3].exercises[1].sets == 4)
    #expect(log.program.closedDays == [4, 7])
    #expect(log.programs.first { $0.id == custom.id }?.steps[1].exercises[2].sets == 3)
    #expect(log.isValid)
}

@Test func measurementFormParsesAndSavesTogether() throws {
    #expect(BodyMetricKind.weight.parse(" 73,4 ") == 73.4)
    #expect(BodyMetricKind.waist.parse("८५.६") == 85.6)
    #expect(BodyMetricKind.bodyFat.parse("٢١٫٥", locale: Locale(identifier: "ar")) == 21.5)
    #expect(BodyMetricKind.bodyFat.parse("100.5") == nil)
    #expect(BodyMetricKind.waist.parse("85,6.1") == nil)

    var log = TrainingLog()
    let saved = log.saveMeasurements([.weight: 73.4, .waist: 85.6, .bodyFat: 21.5], on: sunday, calendar: calendar)
    #expect(saved)
    let id = try #require(log.metrics.first { $0.kind == .weight }?.id)
    let invalid = log.saveMeasurements([.weight: 90, .bodyFat: 101], on: sunday, calendar: calendar)
    #expect(!invalid)
    #expect(log.metrics.first { $0.kind == .weight }?.value == 73.4)
    let updated = log.saveMeasurements([.weight: 73.6], on: sunday, calendar: calendar)
    #expect(updated)
    #expect(log.metrics.count == 3)
    #expect(log.metrics.first { $0.kind == .weight }?.id == id)
    #expect(log.metrics.first { $0.kind == .weight }?.value == 73.6)
    let data = try JSONEncoder().encode(log)
    #expect(try JSONDecoder().decode(TrainingLog.self, from: data).metrics.count == 3)
}

@Test func optionalCoreAndRecoveryCheckIn() throws {
    var log = TrainingLog()
    for offset in 0...2 {
        log.advance(on: day(offset), calendar: calendar)
        let lift = try #require(log.active?.session.exercises.first)
        let core = try #require(TrainingPlan.optionalCore.first)
        let original = log.active?.session.setCount
        log.record(.init(reps: 8, weight: 20), for: lift.id, at: day(offset))
        log.addCore(core)
        #expect(log.active?.session.setCount == original)
        #expect(log.active?.session.exercises.contains { $0.id == core.id } == (offset < 2))
        log.record(.init(reps: 12, weight: nil), for: core.id, at: day(offset))
        #expect(log.active?.requiredSetsLogged == 1)
        log.noteRecovery(energy: 4, soreness: 2)
        log.finish(on: day(offset), calendar: calendar)
        #expect(log.history.last?.energy == 4)
    }
    #expect(log.coreSessionsInCycle == 2)
}

@Test func testRestoreV30Backup() throws {
    let fixture = try testFixtureURL("backup-v3.0.json")
    let log = try JSONDecoder().decode(TrainingLog.self, from: Data(contentsOf: fixture))
    #expect(log.isValid)
    #expect(log.history.count == 5)
    #expect(log.history.reduce(0) { $0 + $1.setCount } == 12)
    #expect(log.metrics.count == 3)
    #expect(log.programs.count == 2)
    #expect(log.history.filter { $0.session.isRest }.count == 1)
}

@Test func projectionSettingsBackupRoundTrip() throws {
    var log = TrainingLog()
    log.setProjection(date: day(7), fromFirst: true, today: sunday, calendar: calendar)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(log))
    #expect(restored.settings?.projectionStartDayKey == "2026-11-08")
    #expect(restored.settings?.fromFirst == true)
    #expect(Array(restored.projection(today: sunday, calendar: calendar).prefix(3)).map(\.kind) == [.step(0), .step(1), .step(2)])
    #expect(restored.projection(today: day(8), calendar: calendar).first?.date == calendar.startOfDay(for: day(8)))
    #expect(DayKey.date(from: "2026-02-30", calendar: calendar) == nil)
    log.setProjection(date: nil, fromFirst: false, today: sunday, calendar: calendar)
    #expect(log.settings?.projectionStartDayKey == nil)
    #expect(log.settings?.projectionStartMode == "current")
}

@Test func coachExampleCanBeReviewedAndApplied() throws {
    let original = TrainingLog().program
    for prompt in [CoachPrompt.changeFormat, CoachPrompt.changeFormat.replacingOccurrences(
        of: #""Back","Glutes""#, with: #""Lower Back","Glutes""#
    )] {
        let proposal = try #require(ProgramChanges.extract(prompt).proposal)
        #expect(ProgramChanges.validate(proposal, program: original).isEmpty)
        let updated = try ProgramChanges.applying(proposal, to: original)
        let pull = try #require(updated.steps.first { $0.name == "Pull A" })
        let added = try #require(pull.exercises.first { $0.name == "Hyperextension" })
        #expect(added.sets == 3)
        #expect(added.muscles == [.back, .glutes])
        #expect(original.steps.first { $0.name == "Pull A" }?.exercises.contains { $0.name == added.name } == false)
    }
}

@Test func coachReplyControlsHideProtocolAndKeepValidActions() throws {
    let response = """
    I prepared your training log.
    ```myworkout-tools
    {"replies":["Show my progress","Show my progress","Log my next set"],"actions":[{"kind":"accessCredentials"},{"kind":"logSet","exercise":"Flat Barbell Bench Press","reps":8,"weightKg":40}]}
    ```
    """
    let message = CoachMessage(role: .assistant, text: response)
    #expect(message.displayText == "I prepared your training log.")
    #expect(message.controls?.suggestions == ["Show my progress", "Log my next set"])
    #expect(message.controls?.actions?.map(\.kind) == [.logSet])
    #expect(CoachMessage(role: .user, text: response).controls == nil)
    #expect(CoachMessage(role: .user, text: response).displayText == response)
}

@Test func coachActionsUseWorkoutMeasurementAndNutritionRules() throws {
    func action(_ json: String) throws -> CoachAction {
        try JSONDecoder().decode(CoachAction.self, from: Data(json.utf8))
    }
    var log = TrainingLog()
    let original = log
    (log, _) = try action(#"{"kind":"startWorkout"}"#).applying(to: log, now: sunday, calendar: calendar)
    let entry = try #require(log.active)
    let lift = try #require(entry.session.exercises.first)
    let set = try action(#"{"kind":"logSet","exercise":"Flat Barbell Bench Press","reps":8,"weightKg":40}"#)
    (log, _) = try set.applying(to: log, now: sunday, calendar: calendar)
    #expect(log.active?.workingSets(for: lift).first?.weight == 40)
    let finish = try action(#"{"kind":"finishWorkout","energy":4,"soreness":2}"#)
    (log, _) = try finish.applying(to: log, now: sunday, calendar: calendar)
    #expect(log.active == nil)
    #expect(log.nextStep == 1)
    #expect(log.visibleHistory.last?.energy == 4)
    #expect(throws: FileFormatError.self) { try set.applying(to: original, now: sunday, calendar: calendar) }

    let measurements = try action(#"{"kind":"saveMeasurements","weightKg":78.5,"waistCm":83,"bodyFatPercent":18}"#)
    (log, _) = try measurements.applying(to: log, now: sunday, calendar: calendar)
    #expect(log.metrics.count == 3)
    let meal = try action(#"{"kind":"logNutrition","label":"Lunch","proteinG":35,"carbsG":45,"fatG":20}"#)
    (log, _) = try meal.applying(to: log, now: sunday, calendar: calendar)
    #expect(log.nutrition(on: sunday, calendar: calendar).kcal == 500)
    let invalid = try action(#"{"kind":"logNutrition","kcal":500,"fatG":20}"#)
    #expect(throws: FileFormatError.self) { try invalid.applying(to: log, now: sunday, calendar: calendar) }
}

@Test func coachLateReplyBelongsToOriginalConversation() throws {
    var workspace = CoachWorkspace()
    workspace.newConversation()
    let first = try #require(workspace.selectedID)
    workspace.add(CoachMessage(role: .user, text: "First question"), to: first)
    workspace.newConversation()
    let second = try #require(workspace.selectedID)
    workspace.add(CoachMessage(role: .user, text: "Second question"), to: second)
    workspace.add(CoachMessage(role: .assistant, text: "First answer"), to: first)
    let reopened = try JSONDecoder().decode(CoachWorkspace.self, from: JSONEncoder().encode(workspace))
    #expect(reopened.selectedID == second)
    #expect(reopened.current?.messages.map(\.text) == ["Second question"])
    #expect(reopened.conversations.first(where: { $0.id == first })?.messages.map(\.text) == ["First question", "First answer"])
}

@Test func workoutVideoLinksStayWithExactExerciseAndRoundTrip() throws {
    var log = TrainingLog()
    var program = log.program.copy(named: "Custom gym")
    program.steps[0].exercises.append(Exercise("Single-arm Landmine Press", 3, 8, 12))
    log.saveProgram(program)
    #expect(log.videoExerciseNames.contains("Single-arm Landmine Press"))
    #expect(log.videoExerciseNames.filter { $0 == "Flat Barbell Bench Press" }.count == 1)

    let link = try #require(WorkoutVideo.fromLink("https://youtu.be/AbCd0123_-Z?t=30"))
    log.setVideo(link, for: "Single-arm Landmine Press")
    let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(restored.isValid)
    #expect(restored.video(for: "Single arm landmine press")?.url?.absoluteString == "https://www.youtube.com/watch?v=AbCd0123_-Z")
    #expect(restored.video(for: "Landmine Press") == nil)
    #expect(WorkoutVideo.fromLink("https://m.youtube.com/shorts/AbCd0123_-Z") != nil)
    #expect(WorkoutVideo.fromLink("https://youtube.com.example.org/watch?v=AbCd0123_-Z") == nil)
    #expect(WorkoutVideo.fromLink("https://www.youtube.com/results?search_query=AbCd0123_-Z") == nil)
    #expect(WorkoutVideo.fromLink("http://youtu.be/AbCd0123_-Z") == nil)
    #expect(YouTubeVideoSearch.selected("K9CAd123_-Z", from: [link]) == nil)
    #expect(YouTubeVideoSearch.selected("NONE", from: [link]) == nil)
    #expect(YouTubeVideoSearch.selected("AbCd0123_-Z\n", from: [link])?.videoID == link.videoID)
}

@Test func workoutVideoCoachActionParsesExerciseName() throws {
    let message = CoachMessage(role: .assistant, text: """
        I can look for a guide.
        ```myworkout-tools
        {"actions":[{"kind":"syncWorkoutVideo","exercise":"Single-arm Landmine Press"}]}
        ```
        """)
    let action = try #require(message.controls?.actions?.first)
    #expect(action.kind == .syncWorkoutVideo)
    #expect(action.exercise == "Single-arm Landmine Press")
}

@Test func localCoachToolCatalogValidatesCallsAndFiltersMissingGuides() throws {
    let catalog = try #require(JSONSerialization.jsonObject(with: Data(LocalCoachTools.listJSON.utf8)) as? [String: Any])
    let tools = try #require(catalog["tools"] as? [[String: Any]])
    #expect(tools.count == CoachActionKind.allCases.count)
    #expect(!tools.contains { ($0["name"] as? String)?.localizedCaseInsensitiveContains("credential") == true })

    let controls = CoachActionProtocol.parse("""
    ```myworkout-tools
    {"calls":[
      {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"syncWorkoutVideo","arguments":{"workouts":["Push A","Pull B"],"videoScope":"missing","videoMatch":"veryLow"}}},
      {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"setVideoPreferences","arguments":{"videoMatch":"veryLow"}}},
      {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"syncWorkoutVideo","arguments":{"apiKey":"not-an-app-tool-argument"}}},
      {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"setCredentials","arguments":{}}}
    ]}
    ```
    """).controls
    #expect(controls?.actions?.map(\.kind) == [.syncWorkoutVideo, .setVideoPreferences])
    let action = try #require(controls?.actions?.first)
    let scope = try #require(action.videoScope)
    #expect(action.videoMatch == .veryLow)
    var log = TrainingLog()
    log.setVideo(WorkoutVideo(videoID: "AbCd0123_-Z"), for: "Flat Barbell Bench Press")
    let names = try scope.exercises(in: log, workouts: action.workouts ?? [], lifts: [])
    #expect(names.contains("T-Bar Row"))
    #expect(names.contains("Incline Dumbbell Press"))
    #expect(!names.contains("Flat Barbell Bench Press"))
    #expect(!names.contains("Bulgarian Split Squat"))
    #expect(throws: FileFormatError.self) {
        try scope.exercises(in: log, workouts: ["No such workout"], lifts: [])
    }
}

@Test func coachWorkoutReadUsesSelectedSessionsAndSharingPreferences() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    complete(&log, offset: 1)
    let body = #"{"kind":"getWorkoutData","workouts":["Push A"],"day":"2026-11-01"}"#
    let action = try JSONDecoder().decode(CoachAction.self, from: Data(body.utf8))
    let result = try LocalCoachTools.read(action, from: log)
    #expect(result.contains("Push A"))
    #expect(result.contains("Flat Barbell Bench Press"))
    #expect(!result.contains("Pull A"))
    #expect(result.contains("\"matchingLoggedSessions\":1"))

    var privacy = CoachPrivacy()
    privacy.workouts = false
    log.coachPrivacy = privacy
    let filtered = try LocalCoachTools.read(action, from: log)
    #expect(filtered.contains("Push A"))
    #expect(!filtered.contains("latestSessions"))
    privacy.program = false
    log.coachPrivacy = privacy
    #expect(throws: FileFormatError.self) { try LocalCoachTools.read(action, from: log) }
}

@Test func coachNavigationRoutesNutritionLocallyAndAcceptsFormPayloads() throws {
    let defaultRoute = try #require(CoachNavigation.command("Open the Nutrition screen", today: sunday, calendar: calendar))
    #expect(defaultRoute.screen == .nutrition)
    #expect(defaultRoute.day == nil)
    let dated = try #require(CoachNavigation.command("Can you open my nutrition for yesterday?", today: sunday, calendar: calendar))
    #expect(dated.screen == .nutrition)
    #expect(dated.day == "2026-10-31")
    #expect(CoachNavigation.command("Show me nutrition totals", today: sunday, calendar: calendar) == nil)
    #expect(CoachNavigation.command("Open Google credentials", today: sunday, calendar: calendar) == nil)
    #expect(CoachNavigation.command("Open add calories", today: sunday, calendar: calendar)?.screen == .addNutrition)

    let payload = """
    ```myworkout-tools
    {"calls":[
      {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"openScreen","arguments":{"screen":"addNutrition","day":"2026-11-01","label":"Dinner","kcal":600,"proteinG":40}}},
      {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"openScreen","arguments":{"screen":"nutrition","apiKey":"hidden"}}}
    ]}
    ```
    """
    let actions = try #require(CoachActionProtocol.parse(payload).controls?.actions)
    #expect(actions.count == 1)
    #expect(actions.first?.screen == .addNutrition)
    #expect(actions.first?.label == "Dinner")
    #expect(actions.first?.kcal == 600)
    #expect(actions.first?.proteinG == 40)
}

@Test func coachDirectCommandsSaveExplicitNutritionAndBodyValues() throws {
    let food = try #require(CoachDirectCommand.entry("Log 2500 kcal, 160g protein, 250g carbs, 80g fat for today",
                                                    today: sunday, calendar: calendar))
    var log = TrainingLog()
    (log, _) = try food.applying(to: log, now: sunday, calendar: calendar)
    let totals = log.nutrition(on: sunday, calendar: calendar)
    #expect(totals.kcal == 2500)
    #expect(totals.protein == 160)
    #expect(totals.carbs == 250)
    #expect(totals.fat == 80)
    let roundTrip = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(roundTrip.isValid)
    #expect(roundTrip.nutritionEntries?.first?.reportedKcal == 2500)
    let body = try #require(CoachDirectCommand.entry("Save my waist as 83 cm", today: sunday, calendar: calendar))
    (log, _) = try body.applying(to: log, now: sunday, calendar: calendar)
    #expect(log.metrics.first?.value == 83)
    #expect(CoachDirectCommand.entry("Log 2500 kcal and 160g protein for today", today: sunday, calendar: calendar) == nil)
    #expect(CoachDirectCommand.entry("Log 83 kg", today: sunday, calendar: calendar) == nil)
    #expect(CoachDirectCommand.entry("Log 2g fat, 3g fat", today: sunday, calendar: calendar) == nil)
}

@Test func coachProgramEditsKeepWorkoutSnapshotsAndCyclePosition() throws {
    func action(_ arguments: String, tool: String) throws -> CoachAction {
        let data = Data("""
        {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\(tool)","arguments":\(arguments)}}
        """.utf8)
        let call = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(LocalCoachTools.decode(call))
    }

    var log = TrainingLog()
    complete(&log, offset: 0)
    let pendingStep = log.program.steps[log.state.pointer].id
    let savedWorkout = try #require(log.visibleHistory.first)
    let step = try #require(log.program.steps.first)
    let lift = try #require(step.exercises.first)
    let edit = try action("""
    {"step":"\(step.id)","exercise":"\(lift.id)","name":"Flat bench press","sets":5,"low":5,
     "high":8,"category":"Compound","restSeconds":180,"muscles":["Chest","Triceps"]}
    """, tool: "editProgramExercise")
    log = try edit.applying(to: log).0
    let edited = try #require(log.program.steps.first?.exercises.first)
    #expect(edited.name == "Flat bench press")
    #expect(edited.id == lift.id)
    #expect(edited.sets == 5 && edited.low == 5 && edited.high == 8)
    #expect(edited.restSeconds == 180 && edited.muscles == [.chest, .triceps])
    #expect(log.visibleHistory.first?.session.exercises.first?.name == savedWorkout.session.exercises.first?.name)

    let addRest = try action(#"{"name":"Recovery block","restStep":true,"position":1}"#, tool: "addProgramStep")
    log = try addRest.applying(to: log).0
    #expect(log.program.steps.first?.name == "Recovery block")
    #expect(log.program.steps.first?.isRest == true)
    #expect(log.program.steps[log.state.pointer].id == pendingStep)

    let move = try action(#"{"step":"Recovery block","position":3}"#, tool: "moveProgramStep")
    log = try move.applying(to: log).0
    #expect(log.program.steps[2].name == "Recovery block")
    #expect(log.program.steps[log.state.pointer].id == pendingStep)

    let settings = try action(#"{"name":"Strength plan","closedDays":[1,7],"skipRestAfterClosedDay":false,"deloadEveryWeeks":8}"#, tool: "editProgram")
    log = try settings.applying(to: log).0
    #expect(log.program.name == "Strength plan" && log.program.closedDays == [1, 7])
    #expect(!log.program.skipRestAfterClosedDay && log.program.deloadEveryWeeks == 8)
    let invalid = try action(#"{"closedDays":[1,2,3,4,5,6,7]}"#, tool: "editProgram")
    #expect(throws: FileFormatError.self) { try invalid.applying(to: log) }
}

@Test func coachTrackingReadsReturnEntryIDsAndHonorSharing() throws {
    func action(_ json: String) throws -> CoachAction {
        try JSONDecoder().decode(CoachAction.self, from: Data(json.utf8))
    }
    let now = try #require(DayKey.date(from: "2026-11-02"))
    let tracker = try action(#"{"kind":"logNutrition","day":"2026-11-02","label":"Lunch","kcal":580,"proteinG":40,"carbsG":60,"fatG":20}"#)
    let measure = try action(#"{"kind":"saveMeasurements","day":"2026-11-02","weightKg":75,"waistCm":82}"#)
    var log = try tracker.applying(to: TrainingLog(), now: now).0
    log = try measure.applying(to: log, now: now).0
    let nutrition = try action(#"{"kind":"getNutritionData","fromDay":"2026-11-01","toDay":"2026-11-03"}"#)
    let body = try action(#"{"kind":"getMeasurementData","day":"2026-11-02","metric":"Waist"}"#)
    let nutritionResult = try LocalCoachTools.read(nutrition, from: log)
    let entryID = try #require(log.nutritionEntries?.first?.id)
    #expect(nutritionResult.contains(entryID.uuidString))
    #expect(nutritionResult.contains(#""kcal":580"#))
    #expect(nutritionResult.contains(#""proteinG":40"#))
    let bodyResult = try LocalCoachTools.read(body, from: log)
    #expect(bodyResult.contains(#""value":82"#))
    #expect(!bodyResult.contains("Weight"))
    var privacy = CoachPrivacy()
    privacy.nutrition = false
    privacy.body = false
    log.coachPrivacy = privacy
    #expect(throws: FileFormatError.self) { try LocalCoachTools.read(nutrition, from: log) }
    #expect(throws: FileFormatError.self) { try LocalCoachTools.read(body, from: log) }
}

@Test func coachSettingsRequireExplicitValuesAndShareReferenceValidation() throws {
    func action(_ json: String) throws -> CoachAction {
        let entry = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return try #require(LocalCoachTools.decode(entry))
    }

    let original = TrainingLog()
    let sharing = try action(#"{"kind":"setCoachSharing","nutritionSharing":false}"#)
    var log = try sharing.applying(to: original).0
    let privacy = try #require(log.coachPrivacy)
    #expect(!privacy.nutrition && privacy.body && privacy.workouts && privacy.program)
    let note = try action(#"{"kind":"saveCoachReference","name":"My program notes","note":"Pause briefly at the top.","enabled":true}"#)
    log = try note.applying(to: log).0
    let saved = try #require(log.coachReferences?.first)
    let edit = try action(#"{"kind":"saveCoachReference","label":"My program notes","enabled":false}"#)
    log = try edit.applying(to: log).0
    let edited = try #require(log.coachReferences?.first)
    #expect(edited.id == saved.id && edited.text == saved.text && !edited.enabled)
    let delete = try action(#"{"kind":"deleteCoachReference","name":"My program notes"}"#)
    log = try delete.applying(to: log).0
    #expect(log.coachReferences?.isEmpty == true)

    let removesCloud = try action(#"{"kind":"deleteICloudBackup","clearDevice":false}"#)
    #expect(removesCloud.clearDevice == false)
    #expect(throws: FileFormatError.self) { try removesCloud.applying(to: log) }
    let invalidCalls = CoachActionProtocol.parse("""
    ```myworkout-tools
    {"actions":[{"kind":"setRestNotifications"},{"kind":"deleteICloudBackup"},
    {"kind":"backUpToGoogle","refreshToken":"bad"},{"kind":"setGoogleAutoBackup","enabled":true}]}
    ```
    """).controls?.actions
    #expect(invalidCalls?.map(\.kind) == [.setGoogleAutoBackup])
    #expect(CoachNavigation.command("Open Google Restore")?.screen == .googleRestore)
    #expect(CoachNavigation.command("Open Coach privacy")?.screen == .coachSettings)
}

@Test func coachCanCreateAnActiveExerciseAndEditItsMuscles() throws {
    func action(_ json: String) throws -> CoachAction {
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return try #require(LocalCoachTools.decode(object))
    }
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let stepID = try #require(log.active?.session.id)
    let prefill = try action(#"{"kind":"openScreen","screen":"exerciseDetails","name":"Cable split squat","low":8,"high":10,"sets":4,"perLeg":true,"muscles":["Quads"],"permanent":true}"#)
    let draft = try prefill.exerciseDraft(in: log, now: sunday)
    #expect(draft.sets == 4 && draft.perLeg && draft.muscles == [.quads])
    #expect(log.active?.session.exercises.contains { $0.name == draft.name } == false)

    let add = try action(#"{"kind":"addCustomExercise","name":"Cable split squat","low":8,"high":10,"sets":4,"perLeg":true,"muscles":["Quads"],"permanent":true}"#)
    log = try add.applying(to: log, now: sunday, calendar: calendar).0
    let exercise = try #require(log.active?.session.exercises.last)
    #expect(exercise.name == draft.name && exercise.sets == 4 && exercise.isExtra == true)
    let planned = log.program.steps.first(where: { $0.id == stepID })?.exercises.last
    #expect(planned?.name == draft.name && planned?.sets == 3)
    #expect(throws: FileFormatError.self) { try add.applying(to: log, now: sunday, calendar: calendar) }

    let muscles = try action(#"{"kind":"setExerciseMuscles","exercise":"Cable split squat","muscles":["Glutes","Quads"]}"#)
    log = try muscles.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.active?.session.exercises.last?.muscles == [.quads, .glutes])
    #expect(log.program.steps.first(where: { $0.id == stepID })?.exercises.last?.muscles == [.quads, .glutes])
    let invalid = try action(#"{"kind":"openScreen","screen":"exerciseDetails","name":"Bad setup","low":15,"high":10}"#)
    #expect(throws: FileFormatError.self) { try invalid.exerciseDraft(in: log) }
}

@Test func coachNutritionPatchPreservesUntouchedFields() throws {
    func action(_ json: String) throws -> CoachAction {
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return try #require(LocalCoachTools.decode(object))
    }
    let originalAction = try action(#"{"kind":"logNutrition","day":"2026-11-01","label":"Lunch","kcal":580,"proteinG":40,"carbsG":60,"fatG":20}"#)
    var log = try originalAction.applying(to: TrainingLog(), now: sunday, calendar: calendar).0
    let original = try #require(log.nutritionEntries?.first)
    let edit = try action("""
    {"kind":"editNutrition","entryID":"\(original.id)","proteinG":45}
    """)
    log = try edit.applying(to: log, now: day(1), calendar: calendar).0
    let edited = try #require(log.nutritionEntries?.first)
    #expect(edited.id == original.id && edited.createdAt == original.createdAt)
    #expect(edited.dayKey == original.dayKey && edited.label == original.label)
    #expect(edited.proteinG == 45 && edited.carbsG == 60 && edited.fatG == 20)
    #expect(edited.kcal == 580 && edited.reportedKcal == 580)

    let derive = try action("""
    {"kind":"editNutrition","entryID":"\(original.id)","deriveCalories":true,"label":""}
    """)
    log = try derive.applying(to: log, now: day(1), calendar: calendar).0
    let derived = try #require(log.nutritionEntries?.first)
    #expect(derived.reportedKcal == nil && derived.kcal == 600 && derived.label == nil)
    let convert = try action("""
    {"kind":"editNutrition","entryID":"\(original.id)","nutritionMode":"calories"}
    """)
    log = try convert.applying(to: log, now: day(1), calendar: calendar).0
    let converted = try #require(log.nutritionEntries?.first)
    #expect(converted.mode == .calories && converted.kcal == 600 && converted.proteinG == nil)
}

@Test func coachSequenceStartsWorkoutLogsSetsAndThenOffersNavigation() throws {
    let log = TrainingLog()
    let message = sequenceMessage("""
    {"calls":[
      {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"startWorkout","arguments":{}}},
      {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"logSet","arguments":{"exercise":"Flat Barbell Bench Press","reps":8,"weightKg":40}}},
      {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"openScreen","arguments":{"screen":"workout","exercise":"Flat Barbell Bench Press"}}}
    ]}
    """, log: log)
    let sequence = try #require(message.pendingActionSequence)
    let outcome = try sequence.applying(to: log, from: message, now: sunday, calendar: calendar)
    #expect(log.active == nil)
    let active = try #require(outcome.log.active)
    let lift = try #require(active.session.exercises.first)
    #expect(active.workingSets(for: lift).first?.weight == 40)
    #expect(outcome.results.keys.sorted() == [0, 1])
    #expect(sequence.navigation?.index == 2)
    #expect(sequence.navigation?.action.screen == .workout)

    // The originating log state is required even when later steps target the newly started workout.
    #expect(throws: FileFormatError.self) {
        try sequence.applying(to: outcome.log, from: message, now: sunday, calendar: calendar)
    }
}

@Test func coachSequenceRejectsInvalidOrPreviouslyRunActions() throws {
    let log = TrainingLog()
    var message = sequenceMessage("""
    {"actions":[{"kind":"startWorkout"},{"kind":"logSet","exercise":"Imaginary lift","reps":8}]}
    """, log: log)
    let sequence = try #require(message.pendingActionSequence)
    #expect(throws: FileFormatError.self) {
        try sequence.applying(to: log, from: message, now: sunday, calendar: calendar)
    }
    #expect(log.active == nil)
    message.actionResults = [0: "Started."]
    #expect(message.pendingActionSequence == nil)
    for actions in [
        #"{"actions":[{"kind":"startWorkout"},{"kind":"logSet","reps":5},{"kind":"openScreen","screen":"today"}]}"#,
        #"{"actions":[{"kind":"startWorkout"},{"kind":"backUpToGoogle"}]}"#,
        #"{"actions":[{"kind":"openScreen","screen":"today"},{"kind":"startWorkout"}]}"#
    ] {
        #expect(sequenceMessage(actions, log: log).pendingActionSequence == nil)
    }
}

private func sequenceMessage(_ json: String, log: TrainingLog) -> CoachMessage {
    var message = CoachMessage(role: .assistant, text: "```myworkout-tools\n" + json + "\n```")
    message.captureActionContext(in: log, day: DayKey.string(from: sunday, calendar: calendar))
    return message
}

@Test func coachChatManagementKeepsOtherChatsAndTheirGuideSelections() throws {
    var workspace = CoachWorkspace()
    workspace.newConversation()
    let firstID = try #require(workspace.selectedID)
    let first = CoachMessage(role: .user, text: "Bench guides")
    workspace.add(first, to: firstID)
    workspace.newConversation()
    let secondID = try #require(workspace.selectedID)
    let second = CoachMessage(role: .user, text: "Workout plan")
    workspace.add(second, to: secondID)
    workspace.videoAssignments = [first.id.uuidString + "|video": "Bench", second.id.uuidString + "|video": "Squat"]

    let open = try #require(LocalCoachTools.decode(["kind": "switchCoachChat", "name": "bench guides"]))
    #expect(try workspace.conversation(open).id == firstID)
    let remove = try #require(LocalCoachTools.decode(["kind": "deleteCoachChat"]))
    #expect(try workspace.conversation(remove, fallbackID: firstID).id == firstID)
    workspace.deleteConversation(firstID)
    #expect(workspace.conversations.map(\.id) == [secondID])
    #expect(workspace.selectedID == secondID)
    #expect(workspace.videoAssignments?.values.sorted() == ["Squat"])
    #expect(LocalCoachTools.decode(["kind": "useCoachGuide", "exercise": "Squat"]) == nil)
}

@Test func coachModelChangesSelectAnExistingProviderWithoutChangingEndpoint() throws {
    var log = TrainingLog()
    var first = AIProvider(name: "Local provider", kind: .openaiCompatible)
    first.baseURL = "https://models.example.com/v1"
    first.model = "model-one"
    first.isActive = true
    var second = AIProvider(name: "Configured provider", kind: .gemini)
    second.model = "model-two"
    let savedFirst = log.saveProvider(first)
    let savedSecond = log.saveProvider(second)
    #expect(savedFirst && savedSecond)
    let change = try #require(LocalCoachTools.decode(["kind": "configureCoachModel", "entryID": second.id.uuidString, "model": "model-three", "enabled": true]))
    let updated = try change.applying(to: log).0
    #expect(updated.activeProvider?.id == second.id)
    #expect(updated.activeProvider?.model == "model-three")
    #expect(updated.activeProvider?.baseURL == second.baseURL)
    #expect(updated.aiProviders?.first?.baseURL == first.baseURL)
    #expect(LocalCoachTools.decode(["kind": "configureCoachModel", "name": second.name, "baseURL": "https://elsewhere.example.com"]) == nil)
    #expect(LocalCoachTools.decode(["kind": "configureCoachModel", "name": second.name, "apiKey": "secret"]) == nil)
    #expect(try ExportFormat(coachFormat: .historyCSV) == .csv)
    #expect(throws: FileFormatError.self) { try ExportFormat(coachFormat: .historyPDF) }
}

@Test func coachNavigationFailuresAreSeparateFromCompletedActions() throws {
    var message = CoachMessage(role: .assistant, text: "Choose the destination.")
    message.failedActions = [2: "Choose a saved exercise."]
    message.actionResults = [0: "Saved today’s nutrition."]
    let restored = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(message))
    #expect(restored.actionResults?[2] == nil)
    #expect(restored.contextText.contains("[App action 3 failed: Choose a saved exercise.]"))
    #expect(restored.contextText.contains("[App action 1: Saved today’s nutrition.]"))
}

@Test func coachSwapPrefillsAndSavesCustomReplacementUsingManualRules() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let workout = try #require(log.active)
    let original = try #require(workout.session.exercises.first)
    let second = try #require(workout.session.exercises.dropFirst().first)
    let route = try #require(LocalCoachTools.decode([
        "kind": "openScreen", "screen": "swapExercise", "exercise": original.name, "replacement": "Low incline cable press",
        "customReplacement": true, "permanent": true
    ]))
    let option = try route.swapReplacement(for: original, in: log)
    #expect(option.name == "Low incline cable press" && option.muscles == original.muscles)
    #expect(log.canSwap(original.id, with: option))
    #expect(!log.canSwap(original.id, with: second))
    let swap = try #require(LocalCoachTools.decode([
        "kind": "swapExercise", "exercise": original.name, "replacement": option.name, "customReplacement": true, "permanent": true
    ]))
    let updated = try swap.applying(to: log, now: sunday, calendar: calendar).0
    #expect(updated.active?.session.exercises.first?.name == option.name)
    #expect(updated.active?.session.exercises.first?.id == original.id)
    #expect(updated.program.steps.first?.exercises.first?.name == option.name)
    log.record(.init(reps: 8, weight: 40), for: original.id, at: sunday)
    #expect(throws: FileFormatError.self) { try swap.applying(to: log, now: sunday, calendar: calendar) }
}

@Test func coachProgramExportCanSelectDifferentSavedProgram() throws {
    var log = TrainingLog()
    let alternative = Program.starter(named: "Alternate plan")
    log.saveProgram(alternative)
    let action = try #require(LocalCoachTools.decode([
        "kind": "exportFile", "format": "programJSON", "program": alternative.id.uuidString
    ]))
    #expect(try action.selectedProgram(in: log).id == alternative.id)
    #expect(log.program.id != alternative.id)
    #expect(LocalCoachTools.decode(["kind": "importFile", "format": "programJSON", "path": "/private/backup.json"]) == nil)
}

@Test func directWorkoutCommandLogsExactSetsAndPreservesNavigationIntent() throws {
    let text = "Start today's workout, then log 2 sets of 8 reps of Flat Barbell Bench Press at 40 kg with 2 RIR, then open the workout"
    let workflow = try #require(CoachDirectCommand.workflow(text, today: sunday, calendar: calendar))
    #expect(workflow.writes.map(\.kind) == [.startWorkout, .logSet, .logSet])
    #expect(workflow.navigation?.screen == .workout)
    #expect(workflow.navigation?.exercise == "Flat Barbell Bench Press")
    let original = TrainingLog()
    let (logged, receipts) = try workflow.applying(to: original, now: sunday, calendar: calendar)
    #expect(receipts.count == 3 && original.active == nil)
    let active = try #require(logged.active)
    let exercise = try #require(active.session.exercises.first)
    let working = active.workingSets(for: exercise)
    #expect(working.count == 2 && working.allSatisfy { $0.reps == 8 && $0.weight == 40 && $0.rir == 0 })
    let invalid = try #require(CoachDirectCommand.workflow("Start workout then log 10 sets of 8 reps of Flat Barbell Bench Press at 40 kg"))
    #expect(throws: FileFormatError.self) {
        try invalid.applying(to: original, now: sunday, calendar: calendar)
    }
    #expect(original.active == nil)
    #expect(CoachDirectCommand.workflow("Log 8 reps of Flat Barbell Bench Press") == nil)
    #expect(CoachDirectCommand.workflow("Log 99999999999999999999 sets of 8 reps of Flat Barbell Bench Press at 40 kg") == nil)
    #expect(CoachDirectCommand.workflow("Start workout then replace everything") == nil)
}

@Test func directFoodAndMeasurementsCanOpenNutritionAfterSaving() throws {
    let text = "Log Lunch: 620 kcal, 40g protein, 70g carbs, 20g fat for today and open the Nutrition section directly"
    let workflow = try #require(CoachDirectCommand.workflow(text, today: sunday, calendar: calendar))
    #expect(workflow.navigation?.screen == .nutrition)
    #expect(workflow.navigation?.day == DayKey.string(from: sunday, calendar: calendar))
    #expect(workflow.writes.first?.label == "Lunch")
    let (logged, _) = try workflow.applying(to: TrainingLog(), now: sunday, calendar: calendar)
    #expect(logged.nutritionEntries?.first?.kcal == 620)
    let readings = try #require(CoachDirectCommand.workflow("Save my weight 75 kg, waist 83 cm, body fat 21%"))
    let measured = try readings.applying(to: logged, now: sunday, calendar: calendar).0
    #expect(measured.metrics.count == 3)
    #expect(CoachDirectCommand.workflow("Log weight 75 kg, weight 76 kg") == nil)
    #expect(CoachDirectCommand.workflow("Could you open the Nutrition section for me?")?.navigation?.screen == .nutrition)
}

@Test func coachRoutesKeepWorkoutFormsOverTheLoggerAndSwitchTabsFromMainNavigation() throws {
    func route(_ text: String) throws -> CoachScreen {
        try #require(CoachNavigation.command(text)?.screen)
    }

    #expect(try route("Open Nutrition").needsMainNavigation == false)
    #expect(try route("Open Add exercise").needsMainNavigation == false)
    #expect(try route("Open Finish workout").needsMainNavigation == false)
    #expect(try route("Open active workout").needsMainNavigation == false)
    #expect(try route("Switch to History").needsMainNavigation)
    #expect(try route("Go to Insights").needsMainNavigation)
    #expect(CoachScreen.historyDetail.needsMainNavigation)
    #expect(CoachScreen.workoutDetail.needsMainNavigation)
}

@Test func coachInsightsUseTheSameVolumeAndStrengthCalculationsAsCharts() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    let volumeAction = try #require(LocalCoachTools.decode(["kind": "getInsights", "insight": "workoutVolume", "day": "2026-11-01"]))
    let volume = try CoachInsights.read(volumeAction, log: log, now: sunday, calendar: calendar)
    let expected = try #require(InsightsCalculator.volumePerWorkout(log.visibleHistory).first)
    #expect(volume.contains("\"volumeKg\":\(Int(expected.kg))"))
    #expect(volume.contains(expected.id.uuidString))

    let lift = try #require(InsightsCalculator.liftNames(log.visibleHistory).first)
    let liftAction = try #require(LocalCoachTools.decode(["kind": "getInsights", "insight": "liftProgress", "exercise": lift, "strengthMetric": "topWeight"]))
    let trend = try LocalCoachTools.read(liftAction, from: log)
    #expect(trend.contains("\"kg\":20"))
    #expect(trend.contains(lift))
    #expect(CoachNavigation.command("Open weekly training volume")?.insight == .weeklyVolume)
    #expect(CoachNavigation.command("Open Lift progress")?.screen == .insight)
}

@Test func coachInsightReadsKeepWorkoutProgramAndNutritionSharingSeparate() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    log.saveNutrition(.init(date: sunday, label: nil, mode: .calories, directKcal: 700, calendar: calendar))
    let trend = try #require(LocalCoachTools.decode(["kind": "getInsights", "insight": "nutritionTrend", "day": "2026-11-01"]))
    let data = try CoachInsights.read(trend, log: log, now: sunday, calendar: calendar)
    #expect(data.contains("\"sevenDayAverageKcal\":100"))
    var privacy = CoachPrivacy()
    privacy.program = false
    privacy.nutrition = false
    log.coachPrivacy = privacy
    #expect(throws: FileFormatError.self) { try LocalCoachTools.read(trend, from: log) }
    let coverage = try #require(LocalCoachTools.decode(["kind": "getInsights", "insight": "muscleCoverage"]))
    let loggedOnly = try LocalCoachTools.read(coverage, from: log)
    #expect(loggedOnly.contains("loggedThisCycle") && !loggedOnly.contains("plannedPerCycle"))
    privacy.workouts = false
    privacy.program = true
    log.coachPrivacy = privacy
    let plannedOnly = try LocalCoachTools.read(coverage, from: log)
    #expect(!plannedOnly.contains("loggedThisCycle") && plannedOnly.contains("plannedPerCycle"))
}

@Test func coachScheduleReadsTheSameProjectionAndCanPreviewWithoutSaving() throws {
    var log = TrainingLog()
    log.setProjection(date: day(4), fromFirst: false, today: sunday, calendar: calendar)
    let read = try #require(LocalCoachTools.decode(["kind": "getSchedule", "day": "2026-11-03", "fromFirst": true]))
    let output = try CoachSchedule.read(read, log: log, now: sunday, calendar: calendar)
    let json = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
    let rows = try #require(json["days"] as? [[String: Any]])
    let expected = log.projectionPreview(start: day(2), fromFirst: true, today: sunday, calendar: calendar)
    #expect(rows.count == 28)
    #expect(rows.compactMap { $0["day"] as? String } == expected.map { DayKey.string(from: $0.date, calendar: calendar) })
    #expect(log.settings?.projectionStartDayKey == "2026-11-05" && log.settings?.fromFirst == false)

    let patch = try #require(LocalCoachTools.decode(["kind": "setProjection", "fromFirst": true]))
    log = try patch.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.settings?.projectionStartDayKey == "2026-11-05" && log.settings?.fromFirst == true)
    let reset = try #require(LocalCoachTools.decode(["kind": "resetProjection"]))
    log = try reset.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.settings?.projectionStartDayKey == nil && log.settings?.fromFirst == false)

    var privacy = CoachPrivacy()
    privacy.workouts = false
    log.coachPrivacy = privacy
    #expect(try !CoachSchedule.read(read, log: log, now: sunday, calendar: calendar).contains("canChange"))
    privacy.program = false
    log.coachPrivacy = privacy
    #expect(throws: FileFormatError.self) { try CoachSchedule.read(read, log: log, now: sunday, calendar: calendar) }
}

@Test func coachCanScheduleByStepNumberAndOpenTomorrowsProjection() throws {
    let input = "Schedule step 3 for tomorrow then open next four weeks from tomorrow"
    let workflow = try #require(CoachDirectCommand.workflow(input, today: sunday, calendar: calendar))
    #expect(workflow.navigation?.day == "2026-11-02")
    #expect(workflow.navigation?.screen == .projection)
    let original = TrainingLog()
    let (changed, _) = try workflow.applying(to: original, now: sunday, calendar: calendar)
    #expect(changed.override(on: day(1), calendar: calendar)?.stepID == original.program.steps[2].id)
    #expect(original.override(on: day(1), calendar: calendar) == nil)
    let conflicted = try #require(LocalCoachTools.decode(["kind": "changeWorkout", "step": original.program.steps[0].name, "position": 3]))
    #expect(throws: FileFormatError.self) { try conflicted.applying(to: original, now: sunday, calendar: calendar) }
}

@MainActor
@Test func coachToolExchangeCorrelatesReadsAndRetainsPreparedScreenAction() async throws {
    let first = """
    ```myworkout-tools
    {"calls":[
      {"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"getNutritionData","arguments":{"day":"2026-11-01"}}},
      {"jsonrpc":"2.0","id":"screen","method":"tools/call","params":{"name":"openScreen","arguments":{"screen":"nutrition","day":"2026-11-01"}}}
    ]}
    ```
    """
    let second = """
    ```myworkout-tools
    {"calls":[{"jsonrpc":"2.0","id":"calendar","method":"tools/call","params":{"name":"getSchedule"}}]}
    ```
    """
    let final = "Your data is available.\n```myworkout-tools\n{\"replies\":[\"Compare another day\"],\"calls\":[]}\n```"
    var replies = [first, second, final]
    var sent: [[ChatTurn]] = []
    let log = TrainingLog()
    let message = try await CoachToolExchange.respond(system: "Use app tools.",
        turns: [.init(role: .user, text: "Open Nutrition for yesterday and show the schedule.")],
        send: { _, messages in sent.append(messages); return replies.removeFirst() },
        read: { CoachToolExchange.results(for: $0, log: log) })
    #expect(sent.count == 3)
    let nutritionResults = try #require(sent[1].last?.text)
    let scheduleResults = try #require(sent[2].last?.text)
    #expect(nutritionResults.contains("\"id\":12") && nutritionResults.contains("matchingEntries"))
    #expect(scheduleResults.contains("\"id\":\"calendar\"") && scheduleResults.contains("days"))
    let restored = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(message))
    #expect(restored.controls?.actions?.first?.screen == .nutrition)
    #expect(restored.controls?.actions?.first?.day == "2026-11-01")
    #expect(restored.followUps == ["Compare another day"])
    #expect(restored.displayText == "Your data is available.")
}

@MainActor
@Test func coachToolExchangeKeepsPreparedActionsIfProviderFollowUpFails() async throws {
    var log = TrainingLog()
    var privacy = CoachPrivacy()
    privacy.body = false
    log.coachPrivacy = privacy
    var rounds = 0
    let message = try await CoachToolExchange.respond(system: "", turns: [], send: { _, turns in
        rounds += 1
        if rounds == 2 {
            #expect(turns.last?.text.contains("\"id\":\"body\"") == true)
            #expect(turns.last?.text.contains("\"isError\":true") == true)
            throw FileFormatError.message("Connection ended.")
        }
        return """
        ```myworkout-tools
        {"calls":[
          {"jsonrpc":"2.0","id":"body","method":"tools/call","params":{"name":"getMeasurementData"}},
          {"jsonrpc":"2.0","id":"save","method":"tools/call","params":{"name":"logNutrition","arguments":{"kcal":350}}}
        ]}
        ```
        """
    }, read: { CoachToolExchange.results(for: $0, log: log) })
    #expect(message.controls?.actions?.map(\.kind) == [.logNutrition])
    #expect(message.contextText.contains("logNutrition"))
    #expect(message.displayText.contains("could not finish"))
}

@Test func coachKeepsIndividualApprovalsInOrderWithoutRetargetingOtherEdits() throws {
    let original = TrainingLog()
    var message = sequenceMessage(#"{"actions":[{"kind":"startWorkout"},{"kind":"logSet","exercise":"Flat Barbell Bench Press","reps":8,"weightKg":40}]}"#, log: original)
    let actions = try #require(message.controls?.actions)
    let started = try actions[0].applying(to: original, now: sunday, calendar: calendar).0
    #expect(throws: FileFormatError.self) {
        try message.validateActionContext([actions[1]], in: started, now: sunday, calendar: calendar)
    }
    message.advanceActionContext(from: original, to: started)
    try message.validateActionContext([actions[1]], in: started, now: sunday, calendar: calendar)
    let recorded = try actions[1].applying(to: started, now: sunday, calendar: calendar).0
    #expect(recorded.active?.setCount == 1)

    let undo = try #require(LocalCoachTools.decode(["kind": "undoSet", "exercise": "Flat Barbell Bench Press"]))
    let stale = sequenceMessage("{}", log: started)
    #expect(throws: FileFormatError.self) {
        try stale.validateActionContext([undo], in: recorded, now: sunday, calendar: calendar)
    }
}

@Test func coachProgramEditsStayBoundToThePreparedProgramAcrossChanges() throws {
    var log = TrainingLog()
    let alternate = Program.starter(named: "Alternate plan")
    log.saveProgram(alternate, on: sunday)
    let implicitEdit = try #require(LocalCoachTools.decode(["kind": "editProgram", "name": "New title"]))
    let namedEdit = try #require(LocalCoachTools.decode(["kind": "editProgram", "program": alternate.name, "name": "Revised plan"]))
    let message = sequenceMessage("{}", log: log)
    log.switchProgram(to: alternate.id)
    #expect(throws: FileFormatError.self) {
        try message.validateActionContext([implicitEdit], in: log, now: day(1), calendar: calendar)
    }
    try message.validateActionContext([namedEdit], in: log, now: day(1), calendar: calendar)
    var updated = alternate
    updated.closedDays = [1, 7]
    log.saveProgram(updated, on: day(1))
    #expect(throws: FileFormatError.self) {
        try message.validateActionContext([namedEdit], in: log, now: day(1), calendar: calendar)
    }
}

@Test func workoutLoggingStartsBlankAndUsesTheLastWorkingSetExactly() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let workout = try #require(log.active)
    let exercise = try #require(workout.session.exercises.first)
    #expect(workout.nextSetInput(for: exercise).weightKg == nil)
    #expect(workout.nextSetInput(for: exercise).reps == nil)
    #expect(workout.nextSetInput(for: exercise).rir == nil)
    try log.setLoggerDefaults(workoutID: workout.id, exerciseID: nil,
                              values: .init(weightKg: 40, reps: 8, rir: 3, goodForm: true),
                              recovery: .init(energy: 4, soreness: 2), now: sunday)
    try log.setLoggerDefaults(workoutID: workout.id, exerciseID: exercise.id,
                              values: .init(weightKg: 45), recovery: nil, now: sunday)
    let withDefaults = try #require(log.active)
    let lift = try #require(withDefaults.session.exercises.first)
    #expect(withDefaults.nextSetInput(for: lift) == .init(weightKg: 45, reps: 8, goodForm: true))
    log.record(.init(reps: 5, weight: 20, isWarmup: true), for: lift.id, at: sunday)
    #expect(log.active?.nextSetInput(for: lift).reps == 8)
    log.record(.init(reps: 10, weight: nil, rir: nil, goodForm: false), for: lift.id, at: sunday)
    #expect(log.active?.nextSetInput(for: lift) == .init(reps: 10, goodForm: false, warmup: false))

    let saved = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(saved.program.steps.first?.setDefaults?.weightKg == 40)
    #expect(saved.program.steps.first?.exercises.first?.setDefaults?.weightKg == 45)
    #expect(saved.program.steps.first?.recoveryDefaults?.soreness == 2)
}

@Test func coachCanSaveAndClearWorkoutDefaultsAndUseRecoveryDefaults() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let action = try #require(LocalCoachTools.decode(["kind": "setWorkoutDefaults", "weightKg": 22, "reps": 6, "energy": 4, "soreness": 1]))
    log = try action.applying(to: log, now: sunday, calendar: calendar).0
    let lift = try #require(log.active?.session.exercises.first)
    let clear = try #require(LocalCoachTools.decode(["kind": "setWorkoutDefaults", "clearDefaultFields": ["reps"]]))
    log = try clear.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.active?.session.setDefaults?.reps == nil)
    #expect(log.active?.session.setDefaults?.weightKg == 22)
    log.record(.init(reps: 8, weight: 22), for: lift.id, at: sunday)
    let finish = try #require(LocalCoachTools.decode(["kind": "finishWorkout"]))
    log = try finish.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.visibleHistory.last?.energy == 4)
    #expect(log.visibleHistory.last?.soreness == 1)
}

@Test func coachCanUseLoggerDefaultsButCanStillRecordExplicitBodyweight() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let workout = try #require(log.active)
    let lift = try #require(workout.session.exercises.first)
    let text = "Log the next set for \(lift.name) using defaults"
    let local = try #require(CoachDirectCommand.workflow(text, today: sunday, calendar: calendar))
    #expect(throws: FileFormatError.self) { try local.applying(to: log, now: sunday, calendar: calendar) }
    try log.setLoggerDefaults(workoutID: workout.id, exerciseID: lift.id, values: .init(weightKg: 40, reps: 8, rir: 2), recovery: nil)
    log = try local.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.active?.workingSets(for: lift).first?.weight == 40)
    let bodyweight = try #require(LocalCoachTools.decode([
        "kind": "logSet", "exercise": lift.name, "useSetDefaults": true, "bodyweight": true, "reps": 9
    ]))
    log = try bodyweight.applying(to: log, now: sunday, calendar: calendar).0
    #expect(log.active?.workingSets(for: lift).last?.weight == nil)
    let carried = try #require(local.writes.first).logSetInput(in: log)
    #expect(carried.reps == 9 && carried.weight == nil && carried.rir == 0)
}

@Test func coachWarmupDraftUsesLoggerTargetsAndLeavesWorkoutUnchanged() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let workout = try #require(log.active)
    let lift = try #require(workout.session.exercises.first)
    let route = try #require(LocalCoachTools.decode([
        "kind": "openScreen", "screen": "workout", "exercise": lift.name, "warmupNumber": 2, "warmupBaseKg": 50
    ]))
    let suggestion = try route.suggestedSetInput(for: lift, in: log)
    let draft = try #require(suggestion)
    #expect(draft.weightKg == 30 && draft.reps == 5 && draft.warmup == true)
    #expect(log.active?.visibleSets(for: lift).isEmpty == true)
    let read = try #require(LocalCoachTools.decode([
        "kind": "getWorkoutSetPlan", "exercise": lift.name, "warmupBaseKg": 50
    ]))
    #expect(try LocalCoachTools.read(read, from: log).contains("\"weightKg\":30"))
    var privacy = CoachPrivacy()
    privacy.program = false
    log.coachPrivacy = privacy
    let filtered = try LocalCoachTools.read(read, from: log)
    #expect(!filtered.contains("\"warmups\"") && !filtered.contains("\"nextSetValues\""))
}

@Test func coachProgramSuggestionCanBeAppliedAndUndoneAsOneStateChange() throws {
    var log = TrainingLog()
    let original = log
    var workspace = CoachWorkspace()
    workspace.newConversation()
    let chatID = try #require(workspace.selectedID)
    var suggestion = CoachMessage(role: .assistant, text: CoachPrompt.changeFormat)
    suggestion.bindProposal(to: log.program)
    workspace.add(suggestion, to: chatID)
    let request = CoachMessage(role: .assistant, text: "I found your program suggestion.")
    workspace.add(request, to: chatID)
    #expect(try workspace.proposalMessage(originID: request.id, selector: nil).id == suggestion.id)
    try workspace.applyProposal(messageID: suggestion.id, to: &log, now: day(1))
    let applied = log
    #expect(workspace.lastAppliedMessageID == suggestion.id)
    #expect(log.program.steps.first { $0.name == "Pull A" }?.exercises.contains { $0.name == "Hyperextension" } == true)
    try workspace.undoProposal(in: &log, now: day(2))
    #expect(log.program.steps.map { $0.exercises.count } == original.program.steps.map { $0.exercises.count })
    #expect(log.program.record.updatedAt > applied.program.record.updatedAt)
    #expect(log.mergingCloud(applied).program.record.updatedAt == log.program.record.updatedAt)
    #expect(workspace.current?.messages.first?.proposalStatus == "dismissed")
}

@Test func coachProgramSuggestionRejectsStaleProgramsAndCannotCopyFromOtherChats() throws {
    var log = TrainingLog()
    var workspace = CoachWorkspace()
    workspace.newConversation()
    let id = try #require(workspace.selectedID)
    var suggestion = CoachMessage(role: .assistant, text: CoachPrompt.changeFormat)
    suggestion.bindProposal(to: log.program)
    workspace.add(suggestion, to: id)
    var edited = log.program
    edited.name = "An edited program"
    log.saveProgram(edited, on: day(1))
    #expect(throws: FileFormatError.self) { try workspace.applyProposal(messageID: suggestion.id, to: &log) }
    #expect(workspace.lastAppliedMessageID == nil)
    let prior = CoachMessage(role: .assistant, text: "Copy this reply.")
    workspace.add(prior, to: id)
    let origin = CoachMessage(role: .assistant, text: "I can copy the last reply.")
    workspace.add(origin, to: id)
    #expect(try workspace.replyToCopy(originID: origin.id, selector: nil) == "Copy this reply.")
    workspace.newConversation()
    let other = try #require(workspace.selectedID)
    let foreign = CoachMessage(role: .assistant, text: "A different chat.")
    workspace.add(foreign, to: other)
    #expect(throws: FileFormatError.self) { try workspace.replyToCopy(originID: origin.id, selector: foreign.id) }
}

@Test func coachStartOffersReturnPromptBeforeChangingTheCycle() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    let date = day(14)
    let workflow = try #require(CoachDirectCommand.workflow("Start workout", today: date, calendar: calendar))
    let prompt = try #require(workflow.returnToTrainingPrompt(in: log, now: date, calendar: calendar))
    #expect(prompt.screen == .returnToTraining && prompt.startAfterGap == true)
    #expect(log.active == nil && log.hasLongGap(on: date, calendar: calendar))
    let choice = try #require(LocalCoachTools.decode(["kind": "resolveGap", "restart": true, "startAfterGap": true]))
    let started = try choice.applying(to: log, now: date, calendar: calendar).0
    #expect(started.active?.step == 0)
    #expect(started.state.restartedCycles == log.state.restartedCycles + 1)
    #expect(CoachNavigation.command("Open return to training")?.screen == .returnToTraining)
}

@Test func coachShareAcceptsExportFormatAndProgramButNoRecipientArguments() throws {
    let share = try #require(LocalCoachTools.decode(["kind": "shareFile", "format": "programJSON", "program": "Strength & Size"]))
    #expect(share.format == .programJSON && share.program == "Strength & Size")
    #expect(LocalCoachTools.decode(["kind": "shareFile", "format": "backupJSON", "recipient": "person@example.com"]) == nil)
    let example = try #require(LocalCoachTools.decode(["kind": "shareFileExample", "format": "historyCSV"]))
    #expect(try ExportFormat(coachFormat: #require(example.format)) == .csv)
}

@Test func coachCanReadCachedModelsWithoutReturningCredentialsOrEndpoint() throws {
    var log = TrainingLog()
    var provider = AIProvider(name: "Saved provider", kind: .openaiCompatible)
    provider.baseURL = "https://example.com/my-endpoint"
    provider.model = "model-active"
    provider.isActive = true
    let initiallySaved = log.saveProvider(provider)
    #expect(initiallySaved)
    var changed = provider
    changed.model = "other-current-model"
    let switched = log.saveProvider(changed)
    #expect(switched)
    let cacheSaved = log.saveFetchedModels([.init(id: "strength-alpha", displayName: nil, created: nil),
                                          .init(id: "vision-alpha", displayName: nil, created: nil)],
                                         for: provider, showAll: true, at: sunday)
    #expect(cacheSaved)
    let saved = try #require(log.activeProvider)
    #expect(saved.model == "other-current-model")
    #expect(saved.hasFreshModels(showAll: true, now: sunday))
    #expect(!saved.hasFreshModels(showAll: false, now: sunday))
    let tool = try #require(LocalCoachTools.decode(["kind": "getCoachModels", "label": "strength"]))
    let models = try LocalCoachTools.read(tool, from: log)
    #expect(models.contains("strength-alpha") && !models.contains("vision-alpha") && !models.contains("my-endpoint"))
    #expect(LocalCoachTools.decode(["kind": "testCoachConnection", "apiKey": "invalid"]) == nil)
    changed.baseURL = "https://example.com/new-endpoint"
    let endpointUpdated = log.saveProvider(changed)
    let staleCacheSaved = log.saveFetchedModels([], for: provider, showAll: false)
    #expect(endpointUpdated && !staleCacheSaved)
}

@Test func coachConnectionCheckOnlySendsTheDiagnosticPrompt() async throws {
    struct Mock: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            #expect(request.url?.path.hasSuffix("/chat/completions") == true)
            let body = try #require(request.httpBody)
            let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let messages = try #require(object["messages"] as? [[String: String]])
            #expect(messages.compactMap { $0["content"] } == ["Reply with OK", "Reply with OK"])
            return HTTPResult(data: Data(#"{"choices":[{"message":{"content":"OK"}}]}"#.utf8), status: 200)
        }
    }
    var provider = AIProvider(name: "Test")
    provider.model = "fixture"
    try await AIClient(provider: provider, key: "fixture-key", http: Mock()).testConnection()
}

@Test func coachHistoryKeepsEveryWorkoutMatchingTheRequestedDate() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    let saved = try #require(log.visibleHistory.first)
    var imported = saved
    imported.record = Record()
    imported.session.name = "An imported session"
    log.history.append(imported)
    let filter = try #require(LocalCoachTools.decode(["kind": "openScreen", "screen": "history", "day": "2026-11-01"]))
    #expect(try filter.matchingHistory(in: log, calendar: calendar).count == 2)
    let detail = try #require(LocalCoachTools.decode(["kind": "openScreen", "screen": "historyDetail", "day": "2026-11-01"]))
    #expect(throws: FileFormatError.self) { try detail.historyDetail(in: log, calendar: calendar) }
    let specific = try #require(LocalCoachTools.decode(["kind": "openScreen", "screen": "historyDetail", "entryID": imported.id.uuidString]))
    #expect(try specific.historyDetail(in: log, calendar: calendar).id == imported.id)
}

@Test func coachPlannedDetailUsesTheRequestedProjectionDayAndStableStepID() throws {
    let log = TrainingLog()
    let plan = try #require(LocalCoachTools.decode(["kind": "openScreen", "screen": "workoutDetail", "day": "2026-11-02"]))
    let result = try plan.plannedWorkout(in: log, today: sunday, calendar: calendar)
    #expect(result.id == log.program.steps[1].id)
    let picked = try #require(LocalCoachTools.decode(["kind": "openScreen", "screen": "workoutDetail", "step": log.program.steps[2].id.uuidString]))
    #expect(try picked.plannedWorkout(in: log, today: sunday, calendar: calendar).id == log.program.steps[2].id)
    let closed = try #require(LocalCoachTools.decode(["kind": "openScreen", "screen": "workoutDetail", "day": "2026-11-07"]))
    #expect(throws: FileFormatError.self) { try closed.plannedWorkout(in: log, today: sunday, calendar: calendar) }
}
