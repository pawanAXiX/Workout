#if DEBUG && os(iOS)
import Foundation
import SwiftUI
import UIKit
import WorkoutCore

/// Only the separate simulator QA app can enter this path. No production store is opened.
@MainActor
enum QualityLaunch {
    static let bundleID = "com.myworkout.traininglog.quality"
    static var enabled: Bool {
        #if targetEnvironment(simulator)
        Bundle.main.bundleIdentifier == bundleID
        #else
        false
        #endif
    }
    static func argument(_ key: String) -> String? {
        let values = ProcessInfo.processInfo.arguments
        guard let index = values.firstIndex(of: key), values.indices.contains(index + 1) else { return nil }
        return values[index + 1]
    }
    static func snapshot() throws -> QualityFixture.Snapshot {
        guard enabled, let name = argument("--quality-fixture"), let fixture = QualityFixture(rawValue: name) else {
            throw FileFormatError.message("Launch the isolated QA app with an explicit --quality-fixture value.")
        }
        guard URLProtocol.registerClass(QualityOfflineProtocol.self) else { throw FileFormatError.message("The QA network block could not be installed.") }
        if let contrast = argument("--quality-contrast"), UIAccessibility.isDarkerSystemColorsEnabled != (contrast == "increased") {
            throw FileFormatError.message("The requested simulator Increase Contrast setting was not applied.")
        }
        if let transparency = argument("--quality-transparency"), UIAccessibility.isReduceTransparencyEnabled != (transparency == "reduced") {
            throw FileFormatError.message("The requested simulator Reduce Transparency setting was not applied.")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let now = argument("--quality-now").flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? Date.now
        return try fixture.make(now: now, calendar: calendar)
    }
    static func route(_ store: WorkoutStore) {
        guard enabled, let route = argument("--quality-screen") else { return }
        let name: String
        switch route {
        case "logger", "restTimer": name = "workout"
        case "workoutSummary": name = "historyDetail"
        case "coachConsent", "coachActionReview": name = "coach"
        case "providerNew": name = "providerManagement"
        case "equipmentEditor": name = "equipmentProfiles"
        case "nutrientEditor": name = "nutrients"
        case "libraryEditor": name = "exerciseLibrary"
        case "historicalExercise", "historicalSet", "historicalSetAdd", "historicalExerciseAdd": name = "editWorkoutLog"
        default: name = route.hasPrefix("insight.") ? "insight" : route
        }
        guard let screen = CoachScreen(rawValue: name) else { store.error = "Unknown QA screen: \(route)"; return }
        var action: CoachAction
        do {
            let data = try JSONSerialization.data(withJSONObject: ["kind": "openScreen", "screen": screen.rawValue])
            action = try JSONDecoder().decode(CoachAction.self, from: data)
        } catch { store.error = "Could not prepare the QA screen: \(error.localizedDescription)"; return }
        let active = store.log.active
        let history = store.log.visibleHistory.last
        let exercise = active?.session.exercises.dropFirst().first ?? store.log.program.steps.first?.exercises.first
        if [.superset, .swapExercise, .exerciseDetails, .exerciseMuscles, .exerciseVideo, .workoutDefaults].contains(screen) { action.exercise = exercise?.id }
        if [.historyDetail, .editWorkoutLog].contains(screen) { action.entryID = history?.id }
        if screen == .editMeasurement { action.entryID = store.log.metrics.last?.id }
        if screen == .editNutrition { action.entryID = store.log.nutritionEntries?.first?.id }
        if [.coachProvider, .coachModelPicker].contains(screen) { action.entryID = store.log.activeProvider?.id }
        if screen == .coachProposal { action.entryID = store.coachWorkspace.current?.messages.last?.id }
        if screen == .glossaryDetail { action.name = "RIR" }
        if screen == .recommendedReps {
            action.program = store.log.program.id.uuidString
            action.step = store.log.program.steps.first?.id.uuidString
            action.exercise = store.log.program.steps.first?.exercises.first?.id
        }
        if screen == .insight {
            action.insight = CoachInsight(rawValue: route.replacingOccurrences(of: "insight.", with: "")) ?? .workoutVolume
            action.exercise = store.log.program.steps.first?.exercises.first?.name
        }
        if route == "restTimer" { store.update { $0.restDeadline = Date.now.addingTimeInterval(120) } }
        if screen == .returnToTraining {
            // This fixture change is confined to the in-memory QA store.
            store.update { log in
                if var state = log.states[log.program.id] {
                    state.lastCompletedDate = Date.now.addingTimeInterval(-21 * 86400)
                    state.gapAcknowledgedFor = nil
                    log.states[log.program.id] = state
                }
            }
        }
        let origin = store.coachWorkspace.current?.messages.last?.id ?? UUID()
        store.coachNavigationQueue.append(.init(action: action, screen: screen, messageID: origin, index: nil))
    }
}

struct QualityAppearance: ViewModifier {
    func body(content: Content) -> some View {
        if QualityLaunch.enabled {
            content
                .preferredColorScheme(QualityLaunch.argument("--quality-appearance") == "dark" ? .dark : .light)
                .environment(\.dynamicTypeSize, QualityLaunch.argument("--quality-text") == "accessibility5" ? .accessibility5 : .large)

        } else { content }
    }
}

struct QualityOfflineHTTPClient: HTTPClient {
    func send(_ request: URLRequest) async throws -> HTTPResult { throw NetworkFailure.offline }
}

private final class QualityOfflineProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { ["https", "http"].contains(request.url?.scheme ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
#endif
