#if WORKOUT_TEST && DEBUG && os(iOS)
import SwiftUI
import UIKit
import WorkoutCore

struct TestLabView: View {
    let store: WorkoutStore
    @Bindable var lab: TestLabState
    @State private var selectedFixture = QualityFixture.typical
    @State private var selectedScreen = CoachScreen.today
    @State private var confirmLoad = false
    @State private var screenSearch = ""

    var body: some View {
        Form {
            Section("My Workout Test") {
                Text("Separate test data. Real HTTP requests, native sync and external video playback are disabled. Coach and food estimates are canned test replies, not actual advice or image analysis.")
                Text("Built, not device-verified. Use the test sheet supplied with this build.").font(.footnote)
            }
            Section("Sample data") {
                Picker("Sample", selection: $selectedFixture) {
                    ForEach(QualityFixture.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Text("Last loaded sample: \(lab.fixture.rawValue). Loading replaces data in My Workout Test only. Your edits in this test app will be lost.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Load Selected Sample", systemImage: "arrow.clockwise") { confirmLoad = true }
                    .disabled(lab.busy || !store.coachBusy.isEmpty || !store.coachActionsInFlight.isEmpty)
            }
            Section("Display previews") {
                Picker("Appearance", selection: $lab.appearance) {
                    ForEach(LabAppearance.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Picker("Text size", selection: $lab.textSize) {
                    Text("Use iPhone setting").tag(LabTextSize.standard)
                    Text("Large accessibility text").tag(LabTextSize.large)
                    Text("Largest accessibility text").tag(LabTextSize.largest)
                }
                Picker("Language preview", selection: $lab.textPreview) {
                    Text("Normal").tag(LabTextPreview.normal)
                    Text("Long sample text").tag(LabTextPreview.longText)
                    Text("Arabic / right-to-left").tag(LabTextPreview.rightToLeft)
                }
                Text("Language previews change locale/direction and show a long sample. Existing untranslated app labels remain English. Increase Contrast, Reduce Motion, Bold Text and Reduce Transparency use your iPhone settings.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Open a screen") {
                TextField("Find screen", text: $screenSearch)
                Picker("Screen", selection: $selectedScreen) {
                    ForEach(CoachScreen.allCases.filter { $0 == selectedScreen || screenSearch.isEmpty || $0.title.localizedCaseInsensitiveContains(screenSearch) || $0.rawValue.localizedCaseInsensitiveContains(screenSearch) }, id: \.self) {
                        Text($0.title + " · " + $0.rawValue).tag($0)
                    }
                }
                Text("Suggested sample: \(QualityRoute.suggestedFixture(for: selectedScreen).rawValue). Screens needing a saved entry or an active workout explain missing prerequisites instead of inventing records.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Open Selected Screen", systemImage: "arrow.up.forward.app") { lab.open(selectedScreen, store: store) }
                    .disabled(lab.busy)
            }
            Section("State component previews") {
                Picker("Preview", selection: $lab.statePreview) {
                    ForEach(LabStatePreview.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Text("These previews show sample loading, empty and error states. To check the actual empty History and Nutrition screens, load the fresh sample.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Show State Preview") { lab.showLab = false }
            }
            Section("Device timings") {
                Button("Measure history scrolling for 15 seconds", systemImage: "scroll") {
                    lab.measureHistoryScrolling(store: store)
                }.disabled(lab.busy || lab.historySampling)
                Text("Load three-years first. This opens History; scroll continuously until the sampling banner disappears. Frame gaps measure foreground display-link delivery, not GPU rendering time.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Measure History, Charts and Export", systemImage: "stopwatch") { measureData() }
                    .disabled(lab.busy)
                ForEach(LabOperation.allCases, id: \.self) { operation in
                    if let time = lab.timings[operation] {
                        LabeledContent(operation.rawValue, value: time.formatted(.number.precision(.fractionLength(1))) + " ms")
                    }
                }
                Text("startup measures store startup; save measures the last durable app save. setSave appears after logging a set. History/charts/export measure data preparation, not scrolling or frame rendering. No data is shared by measuring.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Set-save samples: \(lab.setSaveSamples.count) of the last 30. Median and p95 include the synchronous log-and-save path, before its success announcement.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Diagnostics") {
                Button("Copy Safe Test Report", systemImage: "doc.on.doc") {
                    do { UIPasteboard.general.string = try lab.report(); lab.status = "Copied an allowlisted report with system settings, timings and error categories. No records, keys, chat text, account information or device name." }
                    catch { lab.status = "The diagnostic report could not be encoded." }
                }
                Text("Current tracked route: \(lab.screen.rawValue). Close the screen you are testing before returning here. Reports record its route; they do not include the screen's contents.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if lab.busy { ProgressView("Preparing test data…") }
            if let status = lab.status { Section("Result") { Text(status).textSelection(.enabled) } }
        }
        .workoutFormSurface()
        .navigationTitle("Test Lab")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { lab.showLab = false } } }
        .confirmationDialog("Replace data in My Workout Test?", isPresented: $confirmLoad, titleVisibility: .visible) {
            Button("Load \(selectedFixture.rawValue)", role: .destructive) { loadSample() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This replaces only the isolated test app's records and chats. It does not open or change My Workout's production database.") }
    }

    private func loadSample() {
        guard !lab.busy else { return }
        lab.busy = true; lab.status = nil
        let selected = selectedFixture
        Task {
            defer { lab.busy = false }
            let start = ContinuousClock.now
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
                    return try selected.make(now: Date.now, calendar: calendar)
                }.value
                guard store.loadTestSnapshot(snapshot) else { lab.status = store.error; return }
                lab.resetInteractionTimings()
                lab.fixture = selected
                WorkoutPreferences.shared.set(selected.rawValue, forKey: "test-lab-fixture")
                lab.record(.fixtureLoad, since: start)
                lab.statePreview = .actual
                lab.status = "Loaded \(selected.rawValue). Close Test Lab or choose a screen."
            } catch { lab.recordError(.fixtureFailed); lab.status = error.localizedDescription }
        }
    }

    private func measureData() {
        guard !lab.busy else { return }
        lab.busy = true; lab.status = nil
        let snapshot = store.log
        Task {
            defer { lab.busy = false }
            do {
                let measurements = try await Task.detached(priority: .userInitiated) {
                    func elapsed(_ start: ContinuousClock.Instant) -> Double {
                        let time = start.duration(to: .now).components
                        return Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15
                    }
                    var times: [LabOperation: Double] = [:]
                    var start = ContinuousClock.now
                    let history = snapshot.visibleHistory.sorted { $0.started > $1.started }
                    times[.historyData] = elapsed(start)
                    start = .now
                    let weeks = InsightsCalculator.volumePerWeek(history)
                    let exercise = history.last?.session.exercises.first
                    let progress = exercise.map { InsightsCalculator.exerciseProgress(history, exerciseName: $0.name, exerciseID: $0.exerciseID) } ?? []
                    times[.charts] = elapsed(start)
                    start = .now
                    let bytes = try WorkoutFiles.json(snapshot)
                    times[.export] = elapsed(start)
                    guard !bytes.isEmpty else { throw NetworkFailure.unreadable }
                    return (times, history.count, weeks.count, progress.count)
                }.value
                lab.timings.merge(measurements.0) { _, new in new }
                lab.status = "Prepared \(measurements.1) history entries, \(measurements.2) week summaries and \(measurements.3) lift points on this device. No records were changed."
            } catch { lab.recordError(.actionFailed); lab.status = "Test measurement failed." }
        }
    }
}
#endif
