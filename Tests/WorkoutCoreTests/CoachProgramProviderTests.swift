import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WorkoutCore

private let completeProgramJSON = #"{"name":"Three-step training cycle","programSteps":[{"name":"Upper","exercises":[{"name":"Dumbbell Bench Press","sets":3,"low":8,"high":12,"category":"Compound","muscles":["Chest","Triceps"]}]},{"name":"Recovery","restStep":true},{"name":"Lower","exercises":[{"name":"Goblet Squat","sets":3,"low":10,"high":15,"category":"Compound","muscles":["Quads","Glutes"]}]}]}"#

private struct ProgramProviderFixture: HTTPClient {
    let kind: AIProviderKind
    var truncated = false
    var output = completeProgramJSON

    func send(_ request: URLRequest) async throws -> HTTPResult {
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let response: [String: Any]
        switch kind {
        case .openai, .openaiCompatible:
            let messages = try #require(body["messages"] as? [[String: Any]])
            #expect((messages.first?["content"] as? String)?.contains("JSON schema:") == true)
            #expect((messages.first?["content"] as? String)?.contains("programSteps") == true)
            response = ["choices": [["finish_reason": truncated ? "length" : "stop", "message": ["content": output]]]]
        case .anthropic:
            #expect((body["system"] as? String)?.contains("JSON schema:") == true)
            #expect(body["max_tokens"] as? Int == 8192)
            response = ["stop_reason": truncated ? "max_tokens" : "end_turn", "content": [["type": "text", "text": output]]]
        case .gemini:
            let config = try #require(body["generationConfig"] as? [String: Any])
            #expect(config["responseJsonSchema"] is [String: Any])
            response = ["candidates": [["finishReason": truncated ? "MAX_TOKENS" : "STOP", "content": ["parts": [["text": output]]]]]]
        }
        return .init(data: try JSONSerialization.data(withJSONObject: response), status: 200)
    }
}

@Test(arguments: AIProviderKind.allCases)
func everyProviderCanDraftReviewAndSaveAWholeSeparateProgram(_ kind: AIProviderKind) async throws {
    var provider = AIProvider(name: kind.title, kind: kind)
    provider.model = "fixture-model"
    let client = AIClient(provider: provider, key: "fixture-only", http: ProgramProviderFixture(kind: kind))
    let reply = try await client.draftWorkoutProgram(system: "Coach", messages: [
        .init(role: .user, text: "Create my workout program. I train with dumbbells.")
    ])
    let restored = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(reply))
    let actions = try #require(restored.controls?.actions)
    #expect(actions.count == 1 && actions[0].kind == .createProgram)
    let draft = try actions[0].makeProgramDraft()
    #expect(draft.steps.map(\.name) == ["Upper", "Recovery", "Lower"])
    #expect(draft.steps.filter { !$0.isRest }.flatMap(\.exercises).count == 2)
    let original = TrainingLog()
    let (saved, _) = try actions[0].savingReviewedProgram(draft, to: original)
    #expect(saved.program.id == original.program.id)
    #expect(saved.programs.count == original.programs.count + 1)
    let roundTrip = try TrainingLogArchive.decode(TrainingLogArchive.encode(saved).mapValues(\.payload))
    #expect(roundTrip.programs.last?.steps.map(\.name) == draft.steps.map(\.name))
}

@Test(arguments: AIProviderKind.allCases)
func truncatedProgramRepliesNeverBecomeSaveableActions(_ kind: AIProviderKind) async throws {
    var provider = AIProvider(name: kind.title, kind: kind)
    provider.model = "fixture-model"
    let client = AIClient(provider: provider, key: "fixture-only", http: ProgramProviderFixture(kind: kind, truncated: true))
    await #expect(throws: FileFormatError.self) {
        try await client.draftWorkoutProgram(system: "Coach", messages: [.init(role: .user, text: "Create my workout program")])
    }
}

@Test func fencedJSONDraftsAreAcceptedButPlainAdviceCannotPretendToBeAProgram() throws {
    let reply = try CoachAction.programDraftReply("```json\n" + completeProgramJSON + "\n```")
    #expect(reply.controls?.actions?.first?.kind == .createProgram)
    #expect(throws: FileFormatError.self) { try CoachAction.programDraftReply("Here are three workouts you could try.") }
}
