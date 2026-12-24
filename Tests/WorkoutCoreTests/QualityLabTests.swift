#if DEBUG
import Foundation
import Testing
@testable import WorkoutCore

@Test func timingSamplesIgnoreInvalidValuesAndBoundTheRollingWindow() {
    var samples = LabTimingSeries()
    #expect(samples.median == nil && samples.p95 == nil)
    for value in [Double.nan, .infinity, -1] { samples.record(value) }
    #expect(samples.count == 0)
    for value in 1...40 { samples.record(Double(value)) }
    #expect(samples.count == 30)
    #expect(samples.median == 25.5 && samples.p95 == 39)
}

@Test func labReportIsAllowlistedAndRejectsInvalidTimingValues() throws {
    let report = LabReport(build: "3.4.1 (53)", deviceModel: "iPhone", osVersion: "17.0", screen: .today,
        fixture: .typical, appearance: .dark, textSize: .largest, textPreview: .rightToLeft, statePreview: .actual,
        voiceOver: false, increasedContrast: true, reducedTransparency: true, reducedMotion: false, boldText: true,
        timings: [.startup: 100, .charts: .infinity, .save: -1], recentErrors: Array(repeating: .offline, count: 20),
        sampleCounts: [.setSave: 12, .historyData: -1])
    let json = try report.json()
    let decoded = try JSONDecoder().decode(LabReport.self, from: Data(json.utf8))
    #expect(decoded.timingsMS == ["startup": 100])
    #expect(decoded.timingSampleCounts == ["setSave": 12])
    #expect(decoded.recentErrors.count == 12)
    let keys = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    #expect(Set(keys.keys) == ["build", "deviceModel", "osVersion", "screen", "fixture", "appearance", "textSize", "textPreview", "statePreview", "voiceOver", "increasedContrast", "reducedTransparency", "reducedMotion", "boldText", "timingsMS", "timingSampleCounts", "recentErrors"])
}

@Test func labDirectRoutesUseExactFixtureIDsAndKeepSuggestedPrerequisites() throws {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let snapshot = try QualityFixture.activeWorkout.make(now: Date(timeIntervalSince1970: 1_795_435_200), calendar: calendar)
    for screen in CoachScreen.allCases {
        let action = try QualityRoute.action(screen: screen, log: snapshot.log, workspace: snapshot.coach)
        #expect(action.kind == .openScreen && action.screen == screen)
    }
    #expect(try QualityRoute.action(screen: .editWorkoutLog, log: snapshot.log, workspace: snapshot.coach).entryID == snapshot.log.visibleHistory.last?.id)
    #expect(try QualityRoute.action(screen: .editNutrition, log: snapshot.log, workspace: snapshot.coach).entryID == snapshot.log.nutritionEntries?.first?.id)
    #expect(QualityRoute.suggestedFixture(for: .finishWorkout) == .activeWorkout)
}
#endif

#if DEBUG
@Test func labCannedFoodReplyMatchesCurrentNutrientSchemaIncludingUnknowns() throws {
    let catalog = NutrientDefinition.builtins + [.init(id: "calcium", name: "Calcium", unit: "mg"),
                                               .init(id: "zinc", name: "Zinc", unit: "mg")]
    let prompt = try FoodPhotoEstimate.prompt(catalog: catalog)
    let request = try JSONSerialization.data(withJSONObject: ["messages": [["role": "system", "content": prompt]]])
    let bytes = try QualityLabReply.openAIResponse(requestBody: request, catalog: catalog)
    let root = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    let choices = try #require(root["choices"] as? [[String: Any]])
    let message = try #require(choices.first?["message"] as? [String: Any])
    let content = try #require(message["content"] as? String)
    let estimate = try FoodPhotoEstimate.parse(content, catalog: catalog)
    #expect(estimate.kcal == 550)
    #expect(estimate.nutrients["calcium"] == 120)
    let unknown: Double? = try #require(estimate.nutrients["zinc"])
    #expect(unknown == nil)
    #expect(Set(estimate.nutrients.keys) == Set(catalog.map(\.id)))
    #expect(estimate.assumptions.contains("Canned test estimate"))
}

@Test func labCannedCoachReplyOffersAnActionWithoutMutatingData() throws {
    let bytes = try QualityLabReply.openAIResponse(requestBody: nil, catalog: NutrientDefinition.builtins)
    let root = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    let choices = try #require(root["choices"] as? [[String: Any]])
    let message = try #require(choices.first?["message"] as? [String: Any])
    let content = try #require(message["content"] as? String)
    let actions = try #require(CoachActionProtocol.parse(content).controls?.actions)
    #expect(actions.count == 1 && actions.first?.kind == .logNutrition)
    #expect(content.contains("No network request was made"))
}
#endif
