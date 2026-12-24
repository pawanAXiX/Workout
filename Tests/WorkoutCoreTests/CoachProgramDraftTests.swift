import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WorkoutCore

private func programReply(activate: Bool = false, invalidReps: Bool = false) -> String {
    """
    Here is your complete Upper / Lower cycle.

    ```myworkout-tools
    {"calls":[{"jsonrpc":"2.0","id":"plan","method":"tools/call","params":{"name":"createProgram","arguments":{
      "name":"Upper / Lower","closedDays":[1,7],"deloadEveryWeeks":8,"activateProgram":\(activate),
      "programSteps":[
        {"name":"Upper","focus":"Push and pull","exercises":[
          {"name":"Dumbbell Bench Press","sets":3,"low":8,"high":12,"category":"Compound","restSeconds":120,"muscles":["Chest","Triceps"]},
          {"name":"Dumbbell Row","sets":3,"low":10,"high":15,"category":"Compound","muscles":["Back","Biceps"]}]},
        {"name":"Rest","restStep":true},
        {"name":"Lower","exercises":[
          {"name":"Bulgarian Split Squat","sets":3,"low":8,"high":\(invalidReps ? 2 : 12),"category":"Compound","perLeg":true,"muscles":["Quads","Glutes"]}]}
      ]
    }}}]}
    ```
    """
}

@Test func coachSavesEntireProgramAsOneActionWithoutSwitching() throws {
    let (_, controls) = CoachActionProtocol.parse(programReply())
    let action = try #require(controls?.actions?.first)
    let original = TrainingLog()
    let (log, summary) = try action.applying(to: original)
    let draft = try #require(log.programs.first { $0.name == "Upper / Lower" })
    #expect(summary == "Saved Upper / Lower to Programs.")
    #expect(log.program.id == original.program.id)
    #expect(log.programs.count == original.programs.count + 1)
    #expect(draft.steps.map(\.name) == ["Upper", "Rest", "Lower"])
    #expect(draft.steps.map(\.isRest) == [false, true, false])
    #expect(draft.steps.flatMap(\.exercises).map(\.name) == ["Dumbbell Bench Press", "Dumbbell Row", "Bulgarian Split Squat"])
    #expect(draft.steps[0].exercises[0].restSeconds == 120)
    #expect(draft.steps[2].exercises[0].perLeg)
    #expect(draft.closedDays == [1, 7])
    #expect(draft.deloadEveryWeeks == 8)
    #expect(throws: FileFormatError.self) { try action.applying(to: log) }

    let activate = try #require(CoachActionProtocol.parse(programReply(activate: true)).controls?.actions?.first)
    let (selected, _) = try activate.applying(to: original)
    #expect(selected.program.name == "Upper / Lower")
}

@Test func coachRejectsInvalidOrStarterOnlyProgram() throws {
    let action = try #require(CoachActionProtocol.parse(programReply(invalidReps: true)).controls?.actions?.first)
    #expect(throws: FileFormatError.self) { try action.applying(to: TrainingLog()) }

    let empty = """
    ```myworkout-tools
    {"actions":[{"kind":"createProgram","name":"An empty plan"}]}
    ```
    """
    #expect(CoachActionProtocol.parse(empty).controls?.actions?.isEmpty == true)
    #expect(LocalCoachTools.listJSON.contains("\"programSteps\""))
}

@Test func completeProgramSavePreservesAnInProgressWorkout() throws {
    let date = try #require(DayKey.date(from: "2026-11-23"))
    var original = TrainingLog()
    original.advance(on: date)
    let running = try #require(original.active)
    let action = try #require(CoachActionProtocol.parse(programReply()).controls?.actions?.first)
    let (log, _) = try action.applying(to: original, now: date)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(log))
    #expect(restored.active?.id == running.id)
    #expect(restored.program.id == original.program.id)
    #expect(restored.programs.first { $0.name == "Upper / Lower" }?.steps.map(\.name) == ["Upper", "Rest", "Lower"])

    let activate = try #require(CoachActionProtocol.parse(programReply(activate: true)).controls?.actions?.first)
    let activated = try activate.applying(to:original,now:date).0
    #expect(activated.program.name == "Upper / Lower")
    #expect(activated.suspendedWorkouts?.first?.id == running.id)
    var resumed = activated
    resumed.switchProgram(to:original.program.id,now:date)
    #expect(resumed.active?.id == running.id)
}

@Test func standaloneProgramIntentKeepsOtherChatRequestsOnTheirNormalPath() {
    #expect(CoachAction.requestsStandaloneProgram("Create a complete 3-day workout program with rest days."))
    #expect(CoachAction.requestsStandaloneProgram("Can you make me a new gym routine?"))
    #expect(CoachAction.requestsStandaloneProgram("Create my workout program"))
    #expect(CoachAction.requestsStandaloneProgram("Make a new training program. I have dumbbells."))
    #expect(CoachAction.requestsStandaloneProgram("I want a new workout program. Three days a week."))
    #expect(CoachAction.requestsStandaloneProgram("I need you to create a full body program"))
    #expect(CoachAction.requestsStandaloneProgram("Create a 4-day workout program without changing my active program."))
    #expect(!CoachAction.requestsStandaloneProgram("Create a new meal plan."))
    #expect(!CoachAction.requestsStandaloneProgram("Create a workout program and log today's meal."))
    #expect(!CoachAction.requestsStandaloneProgram("Create a program and activate it."))
    #expect(!CoachAction.requestsStandaloneProgram("Create a workout program. Log my meal too."))
    #expect(!CoachAction.requestsStandaloneProgram("I want to edit my workout program"))
    #expect(!CoachAction.requestsStandaloneProgram("I want a review of my program"))
    #expect(!CoachAction.requestsStandaloneProgram("How do I make a workout program?"))
    #expect(!CoachAction.requestsStandaloneProgram("Do I need to create a workout program?"))
}

@Test func geminiFlashLiteDraftProducesAReviewableProgramWithoutEditingTheLog() async throws {
    struct Gemini: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            #expect(request.url?.path == "/v1beta/models/gemini-2.5-flash-lite:generateContent")
            let data = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let config = try #require(body["generationConfig"] as? [String: Any])
            #expect(config["responseMimeType"] as? String == "application/json")
            let schema = try #require(config["responseJsonSchema"] as? [String: Any])
            #expect(schema["required"] as? [String] == ["name", "programSteps"])
            let properties = try #require(schema["properties"] as? [String: Any])
            #expect(properties["activateProgram"] == nil)
            let draft = """
            {"name":"Two-day dumbbell plan","programSteps":[
                {"name":"Upper","exercises":[{"name":"Dumbbell Bench Press","sets":3,"low":8,"high":12,"category":"Compound","muscles":["Chest"]}]},
                {"name":"Rest","restStep":true},
                {"name":"Lower and Core","exercises":[{"name":"Cable Crunch","sets":2,"low":12,"high":15,"category":"Isolation","muscles":["Core"]}]}
            ]}
            """
            let reply: [String: Any] = ["candidates": [["finishReason": "STOP", "content": ["parts": [
                ["thought": true, "text": "internal reasoning"], ["text": draft]
            ]]]]]
            return .init(data: try JSONSerialization.data(withJSONObject: reply), status: 200)
        }
    }
    var provider = AIProvider(name: "Gemini", kind: .gemini)
    provider.model = "gemini-2.5-flash-lite"
    let client = AIClient(provider: provider, key: "fixture-only", http: Gemini())
    let response = try await client.draftWorkoutProgram(system: "Coach", messages: [
        .init(role: .user, text: "Create a complete workout program with a rest day.")
    ])
    #expect(response.displayText.contains("Review all 3 cycle steps"))
    #expect(!response.displayText.contains("internal reasoning"))
    let savedReply = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(response))
    let action = try #require(savedReply.controls?.actions?.first)
    let original = TrainingLog()
    #expect(action.kind == .createProgram)
    #expect(original.programs.count == 1)
    let (newLog, _) = try action.applying(to: original)
    #expect(newLog.program.id == original.program.id)
    #expect(newLog.programs.last?.steps.last?.exercises.first?.muscles == [.core])
}

@Test func structuredDraftDoesNotSurfaceAnIncompleteSaveAction() {
    #expect(throws: FileFormatError.self) {
        try CoachAction.programDraftReply(#"{"name":"Incomplete","programSteps":[{"name":"Workout"}]}"#)
    }
    #expect(throws: FileFormatError.self) {
        try CoachAction.programDraftReply(#"{"name":"Activate immediately","activateProgram":true,"programSteps":[]}"#)
    }
}

@Test func reviewedDraftEditsAreSavedAsASeparateProgram() throws {
    let action = try #require(CoachActionProtocol.parse(programReply()).controls?.actions?.first)
    let original = TrainingLog()
    var reviewed = try action.makeProgramDraft()
    reviewed.name = "  Edited upper and lower  "
    reviewed.steps[0].exercises[0].sets = 4
    reviewed.closedDays = [2]
    let (updated, receipt) = try action.savingReviewedProgram(reviewed, to: original)
    #expect(receipt == "Saved Edited upper and lower to Programs.")
    #expect(updated.program.id == original.program.id)
    let saved = try #require(updated.programs.last)
    #expect(saved.id == reviewed.id)
    #expect(saved.steps[0].exercises[0].sets == 4)
    #expect(saved.closedDays == [2])
    #expect(throws: FileFormatError.self) { try action.savingReviewedProgram(reviewed, to: updated) }
}
