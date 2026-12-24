#if WORKOUT_TEST && DEBUG && os(iOS)
import Foundation
import Darwin
import Observation
import SwiftUI
import UIKit
import WorkoutCore

@MainActor @Observable
final class TestLabState {
    static let shared = TestLabState()
    var fixture = QualityFixture(rawValue: WorkoutPreferences.shared.string(forKey: "test-lab-fixture") ?? "fresh") ?? .fresh
    var appearance = LabAppearance.system
    var textSize = LabTextSize.standard
    var textPreview = LabTextPreview.normal
    var statePreview = LabStatePreview.actual
    var screen = CoachScreen.today
    var showLab = true
    var busy = false
    var status: String?
    var recentErrors: [LabErrorCode] = []
    var timings: [LabOperation: Double] = [:]
    var setSaveSamples = LabTimingSeries()
    var historySampling = false
    @ObservationIgnored private var frameSampler: TestLabFrameSampler?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    var pendingRoute: CoachAction?
    let launched = ContinuousClock.now

    func record(_ operation: LabOperation, since start: ContinuousClock.Instant) {
        let value = start.duration(to: .now).components
        timings[operation] = Double(value.seconds) * 1000 + Double(value.attoseconds) / 1e15
        if operation == .setSave, let elapsed = timings[operation] {
            setSaveSamples.record(elapsed)
            timings[.setSaveMedian] = setSaveSamples.median
            timings[.setSaveP95] = setSaveSamples.p95
        }
    }

    func measureHistoryScrolling(store: WorkoutStore) {
        stopHistorySampling()
        open(.history, store: store)
        guard pendingRoute?.screen == .history else { return }
        historyTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled, !showLab, screen == .history else { return }
            historySampling = true
            let sampler = TestLabFrameSampler()
            frameSampler = sampler
            sampler.start()
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            stopHistorySampling()
        }
    }

    func stopHistorySampling() {
        historyTask?.cancel()
        historyTask = nil
        guard let frameSampler else { return }
        timings[.historyFrameGapP95] = frameSampler.stop()
        self.frameSampler = nil
        historySampling = false
        status = "History frame sampling finished. The frame-gap percentile includes idle time and scrolling; it is not a scrolling-only FPS measurement."
    }
    func recordError(_ code: LabErrorCode) {
        recentErrors.append(code); recentErrors = Array(recentErrors.suffix(12))
    }

    func resetInteractionTimings() {
        stopHistorySampling()
        setSaveSamples = LabTimingSeries()
        for operation in [LabOperation.setSave, .setSaveMedian, .setSaveP95, .historyFrameGapP95] {
            timings.removeValue(forKey: operation)
        }
    }
    static func installNetworkBlock() {
        if !URLProtocol.registerClass(TestLabOfflineProtocol.self) {
            shared.recordError(.offline)
        }
    }
    func report() throws -> String {
        let info = Bundle.main
        let build = "\(info.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(info.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))"
        var system = utsname(); uname(&system)
        let hardware = withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return try LabReport(build: build, deviceModel: hardware, osVersion: UIDevice.current.systemVersion,
            screen: screen, fixture: fixture, appearance: appearance, textSize: textSize, textPreview: textPreview,
            statePreview: statePreview, voiceOver: UIAccessibility.isVoiceOverRunning,
            increasedContrast: UIAccessibility.isDarkerSystemColorsEnabled, reducedTransparency: UIAccessibility.isReduceTransparencyEnabled,
            reducedMotion: UIAccessibility.isReduceMotionEnabled, boldText: UIAccessibility.isBoldTextEnabled,
            timings: timings, recentErrors: recentErrors, sampleCounts: [.setSave: setSaveSamples.count]).json()
    }
    func open(_ destination: CoachScreen, store: WorkoutStore) {
        do {
            let action = try QualityRoute.action(screen: destination, log: store.log, workspace: store.coachWorkspace)
            let request = CoachNavigationRequest(action: action, screen: destination, messageID: UUID(), index: nil)
            try store.validateCoachNavigation(request)
            screen = destination; statePreview = .actual
            pendingRoute = action; showLab = false
        } catch { status = error.localizedDescription + " Suggested sample: " + QualityRoute.suggestedFixture(for: destination).rawValue }
    }
    func finishDismiss(store: WorkoutStore) {
        guard let action = pendingRoute, let screen = action.screen else { return }
        pendingRoute = nil
        store.coachNavigationQueue.append(.init(action: action, screen: screen, messageID: UUID(), index: nil))
    }
}

private final class TestLabOfflineProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { ["http", "https"].contains(request.url?.scheme ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

struct TestLabHTTPClient: HTTPClient {
    let catalog: [NutrientDefinition]
    let failing: Bool
    func send(_ request: URLRequest) async throws -> HTTPResult {
        try await Task.sleep(for: .milliseconds(400))
        if failing {
            await MainActor.run { TestLabState.shared.recordError(.offline) }
            throw NetworkFailure.offline
        }
        return HTTPResult(data: try QualityLabReply.openAIResponse(requestBody: request.httpBody, catalog: catalog), status: 200)
    }
}
#endif
