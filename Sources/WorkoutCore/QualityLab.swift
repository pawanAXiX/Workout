#if DEBUG
import Foundation

package enum LabAppearance: String, CaseIterable, Codable, Sendable { case system, light, dark }
package enum LabTextSize: String, CaseIterable, Codable, Sendable { case standard, large, largest }
package enum LabTextPreview: String, CaseIterable, Codable, Sendable { case normal, longText, rightToLeft }
package enum LabStatePreview: String, CaseIterable, Codable, Sendable { case actual, empty, loading, error }
package enum LabOperation: String, CaseIterable, Codable, Sendable {
    case startup, save, fixtureLoad, historyData, charts, export, readDecode, setSave
    case setSaveMedian, setSaveP95, historyFrameGapP95
}

package struct LabTimingSeries {
    private var values: [Double] = []
    package init() {}
    package var count: Int { values.count }
    package mutating func record(_ value: Double) {
        guard value.isFinite && value >= 0 else { return }
        values.append(value)
        values = Array(values.suffix(30))
    }
    package var median: Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
    package var p95: Double? {
        guard !values.isEmpty else { return nil }
        return values.sorted()[max(0, Int(ceil(Double(values.count) * 0.95)) - 1)]
    }
}
package enum LabErrorCode: String, Codable, Sendable { case actionFailed, storageUnavailable, fixtureFailed, offline }

/// An allowlisted report: no log, provider, account, chat, free-form error or
/// device-name field exists. Screen/fixture identifiers come only from enums.
package struct LabReport: Codable, Sendable {
    package let build: String
    package let deviceModel: String
    package let osVersion: String
    package let screen: String
    package let fixture: String
    package let appearance: LabAppearance
    package let textSize: LabTextSize
    package let textPreview: LabTextPreview
    package let statePreview: LabStatePreview
    package let voiceOver: Bool
    package let increasedContrast: Bool
    package let reducedTransparency: Bool
    package let reducedMotion: Bool
    package let boldText: Bool
    package let timingsMS: [String: Double]
    package let timingSampleCounts: [String: Int]?
    package let recentErrors: [LabErrorCode]

    package init(build: String, deviceModel: String, osVersion: String, screen: CoachScreen,
                 fixture: QualityFixture, appearance: LabAppearance, textSize: LabTextSize,
                 textPreview: LabTextPreview, statePreview: LabStatePreview, voiceOver: Bool,
                 increasedContrast: Bool, reducedTransparency: Bool, reducedMotion: Bool,
                 boldText: Bool, timings: [LabOperation: Double], recentErrors: [LabErrorCode],
                 sampleCounts: [LabOperation: Int] = [:]) {
        self.build = String(build.prefix(40)); self.deviceModel = String(deviceModel.prefix(80))
        self.osVersion = String(osVersion.prefix(40)); self.screen = screen.rawValue
        self.fixture = fixture.rawValue; self.appearance = appearance; self.textSize = textSize
        self.textPreview = textPreview; self.statePreview = statePreview; self.voiceOver = voiceOver
        self.increasedContrast = increasedContrast; self.reducedTransparency = reducedTransparency
        self.reducedMotion = reducedMotion; self.boldText = boldText
        self.timingsMS = Dictionary(uniqueKeysWithValues: timings.filter { $0.value.isFinite && $0.value >= 0 }.map { ($0.key.rawValue, $0.value) })
        let counts = Dictionary(uniqueKeysWithValues: sampleCounts.filter { (1...30).contains($0.value) }.map { ($0.key.rawValue, $0.value) })
        self.timingSampleCounts = counts.isEmpty ? nil : counts
        self.recentErrors = Array(recentErrors.suffix(12))
    }

    package func json() throws -> String { String(decoding: try WorkoutFiles.json(self), as: UTF8.self) }
}

package enum QualityRoute {
    package static func action(screen: CoachScreen, log: TrainingLog, workspace: CoachWorkspace) throws -> CoachAction {
        var action = CoachAction(kind: .openScreen, screen: screen)
        let history = log.visibleHistory.last
        let exercise = log.active?.session.exercises.dropFirst().first ?? log.program.steps.first?.exercises.first
        if [.superset, .swapExercise, .exerciseDetails, .exerciseMuscles, .exerciseVideo, .workoutDefaults].contains(screen) { action.exercise = exercise?.id }
        if [.historyDetail, .editWorkoutLog].contains(screen) { action.entryID = history?.id }
        if screen == .editMeasurement { action.entryID = log.metrics.last?.id }
        if screen == .editNutrition { action.entryID = log.nutritionEntries?.first?.id }
        if [.coachProvider, .coachModelPicker].contains(screen) { action.entryID = log.activeProvider?.id }
        if screen == .coachProposal { action.entryID = workspace.current?.messages.last?.id }
        if screen == .glossaryDetail { action.name = "RIR" }
        if screen == .recommendedReps {
            action.program = log.program.id.uuidString
            action.step = log.program.steps.first?.id.uuidString
            action.exercise = log.program.steps.first?.exercises.first?.id
        }
        if screen == .insight {
            action.insight = .workoutVolume
            action.exercise = log.program.steps.first?.exercises.first?.name
        }
        return action
    }

    package static func suggestedFixture(for screen: CoachScreen) -> QualityFixture {
        if [.workout, .finishWorkout, .swapExercise, .addExercise, .sessionEquipment, .superset].contains(screen) { return .activeWorkout }
        if [.history, .insights, .insight, .bodyTrends].contains(screen) { return .threeYears }
        return .typical
    }
}

/// Canned protocol reply generation is pure and testable on Linux. It never
/// contacts a provider or derives nutrition from the selected image.
package enum QualityLabReply {
    package static func openAIResponse(requestBody: Data?, catalog: [NutrientDefinition]) throws -> Data {
        let body = requestBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let messages = body?["messages"] as? [[String: Any]] ?? []
        let isFood = messages.contains { ($0["role"] as? String) == "system" && ($0["content"] as? String)?.contains("Estimate the food and portion") == true }
        let content: String
        if isFood {
            let known = ["protein": 35.0, "carbs": 60.0, "fat": 18.0, "calcium": 120.0]
            let values: [String: Any] = Dictionary(uniqueKeysWithValues: catalog.map {
                ($0.id, known[$0.id].map { $0 as Any } ?? NSNull())
            })
            let food: [String: Any] = ["label": "Sample meal", "kcal": 550, "nutrients": values,
                "assumptions": "Canned test estimate. The selected image was not sent anywhere; these values do not describe it."]
            content = String(decoding: try JSONSerialization.data(withJSONObject: food), as: UTF8.self)
        } else {
            content = "Local test reply. No network request was made. Review this sample meal before saving.\n\n```myworkout-tools\n{\"actions\":[{\"kind\":\"logNutrition\",\"label\":\"Test meal\",\"kcal\":550}]}\n```"
        }
        return try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
    }
}
#endif
