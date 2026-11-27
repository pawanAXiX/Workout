import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import WorkoutStorage
@testable import WorkoutCore

private let mealJSON = #"{"label":"Rice and chicken","kcal":620,"nutrients":{"protein":35,"carbs":70,"fat":null,"calcium":120},"assumptions":"Estimated one plate; cooking oil unknown."}"#

@Test func foodPhotoUsesSavedCatalogAndRejectsUnknownFieldsOrInvalidAmounts() throws {
    var log = TrainingLog()
    try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
    #expect(try FoodPhotoEstimate.prompt(catalog: log.nutrients).contains("calcium"))
    #expect(throws: FileFormatError.self) { try log.addNutrient(.init(id: "protein", name: "Duplicate", unit: "mg")) }
    let estimate = try FoodPhotoEstimate.parse(mealJSON, catalog: log.nutrients)
    #expect(estimate.nutrients["fat"]! == nil)
    #expect(throws: FileFormatError.self) { try FoodPhotoEstimate.parse(mealJSON, catalog: NutrientDefinition.builtins) }
    #expect(throws: FileFormatError.self) { try FoodPhotoEstimate.parse(mealJSON.replacingOccurrences(of: "620", with: "0"), catalog: log.nutrients) }
    #expect(throws: FileFormatError.self) { try FoodPhotoEstimate.parse(mealJSON.replacingOccurrences(of: "120", with: "-2"), catalog: log.nutrients) }
    let restored = try JSONDecoder().decode(TrainingLog.self, from: WorkoutFiles.json(log))
    #expect(restored.nutrientDefinitions == log.nutrientDefinitions)
}

@Test func coachPhotoSavePreservesUnknownsAndCustomNutrients() throws {
    var log = TrainingLog()
    try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
    let entry = try FoodPhotoEstimate.parse(mealJSON, catalog: log.nutrients).entry(on: .now)
    let message = CoachMessage.foodPhoto(entry, catalog: log.nutrients)
    #expect(log.nutritionEntries == nil)
    let action = try #require(message.controls?.actions?.first)
    let (saved, _) = try action.applying(to: log)
    let meal = try #require(saved.nutritionEntries?.first)
    #expect(meal.kcal == 620 && meal.proteinG == 35 && meal.carbsG == 70 && meal.fatG == nil)
    #expect(meal.nutrientAmounts?["calcium"] == 120)
    #expect(meal.photoAssumptions == entry.photoAssumptions)
    #expect(saved.nutrition(on: .now).hasMacros)
    var edit = CoachAction(kind: .editNutrition, label: "Edited meal")
    edit.entryID = meal.id
    let (edited, _) = try edit.applying(to: saved)
    #expect(edited.nutritionEntries?.first?.fatG == nil)
    #expect(edited.nutritionEntries?.first?.nutrientAmounts?["calcium"] == 120)
    #expect(String(decoding: WorkoutFiles.nutritionCSV(saved), as: UTF8.self).contains("calcium_mg"))
    var invalid = action; invalid.nutrientAmounts = ["invented": 5]
    #expect(throws: FileFormatError.self) { try invalid.applying(to: log) }
}

@Test func foodPhotoImageBodiesUseEachProviderFormat() async throws {
    struct Mock: HTTPClient {
        let kind: AIProviderKind
        func send(_ request: URLRequest) async throws -> HTTPResult {
            let bytes = try #require(request.httpBody)
            let root = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            let encoded = String(decoding: try #require(request.httpBody), as: UTF8.self)
            #expect(encoded.contains(Data([1,2,3]).base64EncodedString()))
            let reply: String
            switch kind {
            case .openai, .openaiCompatible:
                let messages = try #require(root["messages"] as? [[String: Any]])
                #expect((messages.last?["content"] as? [[String: Any]])?.last?["type"] as? String == "image_url")
                reply = #"{"choices":[{"message":{"content":"ok"}}]}"#
            case .anthropic:
                let messages = try #require(root["messages"] as? [[String: Any]])
                let blocks = try #require(messages.last?["content"] as? [[String: Any]])
                #expect((blocks.last?["source"] as? [String: Any])?["media_type"] as? String == "image/jpeg")
                reply = #"{"content":[{"type":"text","text":"ok"}]}"#
            case .gemini:
                let messages = try #require(root["contents"] as? [[String: Any]])
                #expect((messages.last?["parts"] as? [[String: Any]])?.last?["inline_data"] != nil)
                reply = #"{"candidates":[{"content":{"parts":[{"text":"ok"}]}}]}"#
            }
            return .init(data: Data(reply.utf8), status: 200)
        }
    }
    for kind in AIProviderKind.allCases {
        var provider = AIProvider(name: "Vision", kind: kind); provider.model = "test"
        let client = AIClient(provider: provider, key: "test", http: Mock(kind: kind))
        #expect(try await client.send(system: "Estimate", messages: [.init(role: .user, text: "meal", jpeg: Data([1,2,3]))]) == "ok")
    }
}
