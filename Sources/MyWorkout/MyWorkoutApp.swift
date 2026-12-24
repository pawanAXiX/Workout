#if os(iOS)
import WorkoutCore
import WorkoutStorage
import WorkoutSystem
import Observation
import SwiftUI
import UserNotifications
import UIKit


struct WorkoutRecoveryIssue: Identifiable {
    enum Action { case settings, retryRestAlerts, retryCloudSync }
    let id = UUID()
    let title: String
    let message: String
    let action: Action
    var actionTitle: String {
        switch action {
        case .settings: "Open Settings"
        case .retryRestAlerts, .retryCloudSync: "Retry"
        }
    }
}

@MainActor
@Observable
final class WorkoutStore {
    private(set) var log: TrainingLog
    private(set) var coachWorkspace = CoachWorkspace()
    @ObservationIgnored var coachTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var progressionSuggestionTask: Task<Void, Never>?
    @ObservationIgnored var progressionSuggestionRequestID: UUID?
    @ObservationIgnored var progressionSuggestionFingerprint: String?
    @ObservationIgnored var progressionSuggestionRetryAfter: Date?
    var coachBusy: Set<UUID> = []
    var coachActionsInFlight: Set<String> = []
    var coachConversionStatus: [UUID: String] = [:]
    var coachDrafts: [UUID: String] = [:]
    var coachEmptyDraft = ""
    var coachTransientPhotos: [UUID: Data] = [:]
    var coachAttachmentDrafts: [UUID: [CoachAttachment]] = [:]
    var coachPhotoDrafts: [UUID: Data] = [:]
    var coachEmptyAttachments: [CoachAttachment] = []
    var coachEmptyPhoto: Data?
    var coachNavigationQueue: [CoachNavigationRequest] = []
    var coachNavigation: CoachNavigationRequest? { coachNavigationQueue.first }
    private var coachOverlayTokens: Set<UUID> = []
    var coachOverlayPresented: Bool { !coachOverlayTokens.isEmpty }
    func setCoachOverlay(_ id: UUID, presented: Bool) {
        if presented { coachOverlayTokens.insert(id) } else { coachOverlayTokens.remove(id) }
    }
    var coachTabVisible = false
    var coachLoggerVisible = false
    var workoutLoggerDraft: WorkoutLoggerDraft?
    var cachedLoggerDrafts: [UUID:WorkoutLoggerDraft] = [:]
    let videoSync = WorkoutVideoSync()
    var google = GoogleBackupController()
    var error: String? {
        didSet {
            #if WORKOUT_TEST
            if error != nil { TestLabState.shared.recordError(.actionFailed) }
            #endif
        }
    }
    var recoveryIssue: WorkoutRecoveryIssue?
    private(set) var isReady = false
    var showOnboarding = false
    @ObservationIgnored private var openingStorage = false
    private(set) var storageFailure: String?
    var openLogger = false
    var pendingLaunchURL: URL?
    var quickSetFeedback: WorkoutCommandFeedback?
    @ObservationIgnored var announcedQuickSetFeedbackID: UUID?
    var cloudBusy = false
    var cloudStatus: String?
    var cloudEnabled = WorkoutPreferences.shared.bool(forKey: "workout-cloud-sync") {
        didSet { WorkoutPreferences.shared.set(cloudEnabled, forKey: "workout-cloud-sync") }
    }
    @ObservationIgnored var activityTask: Task<Void, Never>?
    @ObservationIgnored private var cloudTask: Task<Void, Never>?
    @ObservationIgnored private var database: (any WorkoutDatabase)?
    @ObservationIgnored private var records: [String: WorkoutRow] = [:]

    init() {
        log = TrainingLog()
        #if WORKOUT_TEST
        TestLabState.installNetworkBlock()
        cloudEnabled = false
        google.automatic = false
        #endif
        #if DEBUG
        if QualityLaunch.enabled {
            do {
                let fixture = try QualityLaunch.snapshot()
                log = fixture.log; coachWorkspace = fixture.coach
                database = try SQLiteWorkoutDatabase(path: ":memory:")
                try persist(log, coach: coachWorkspace)
            } catch {
                self.error = "The isolated QA fixture could not load: \(error.localizedDescription)"
                database = nil
            }
            isReady = true
            return
        }
        #endif
    }

    func bootstrap() async {
        guard !isReady, !openingStorage else { return }
        // Storage adapters are main-actor isolated. Show a noninteractive loading state
        // before opening/migrating; never expose an empty writable log.
        await Task.yield()
        guard !isReady, !openingStorage else { return }
        await openStorage()
        isReady = true
        if storageFailure == nil { connectWatch() }
        #if WORKOUT_TEST
        TestLabState.shared.record(.startup, since: TestLabState.shared.launched)
        #endif
    }

    #if WORKOUT_TEST
    func loadTestSnapshot(_ snapshot: QualityFixture.Snapshot) -> Bool {
        guard Bundle.main.bundleIdentifier == "com.myworkout.traininglog.test",
              coachBusy.isEmpty, coachActionsInFlight.isEmpty else {
            error = "Wait for current test actions to finish before changing sample data."; return false
        }
        cancelProgressionSuggestionRefresh()
        guard commit(snapshot.log, coach: snapshot.coach) else { return false }
        error = nil
        workoutLoggerDraft = nil; cachedLoggerDrafts = [:]
        coachNavigationQueue = []; coachDrafts = [:]; coachEmptyDraft = ""
        coachAttachmentDrafts = [:]; coachPhotoDrafts = [:]; coachEmptyAttachments = []; coachEmptyPhoto = nil; coachTransientPhotos = [:]
        return true
    }
    #endif

    func retryStorage() {
        guard storageFailure != nil, !openingStorage else { return }
        Task {
            await openStorage()
            if storageFailure == nil { connectWatch() }
        }
    }

    private func openStorage() async {
        guard !openingStorage else { return }
        openingStorage = true
        defer { openingStorage = false }
        do {
            let storage = try openWorkoutDatabase()
            database = storage
            records = try storage.read()
            let snapshot = records
            let legacy = snapshot.isEmpty ? WorkoutPreferences.shared.data(forKey: "workout-log-v1") : nil
            let initial = log
            let now = Date.now
            let prepared = try await Task.detached(priority: .userInitiated) {
                var value: TrainingLog
                if snapshot["index"] != nil {
                    value = try TrainingLogArchive.decode(snapshot.mapValues(\.payload))
                    value.updateBuiltInPlan(on: now)
                } else {
                    guard snapshot.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                    value = try legacy.map { try TrainingLog.migrate($0) } ?? initial
                }
                try value.reconcileExerciseCatalog()
                value.applyNutritionDefaults(on: now)
                let coach = snapshot["coach-local"].flatMap { try? JSONDecoder().decode(CoachWorkspace.self, from: $0.payload) }
                let encoded = try TrainingLogArchive.encode(value).mapValues {
                    WorkoutRow(updatedAt: $0.record.updatedAt, softDeleted: $0.record.isDeleted, payload: $0.payload)
                }
                return (value, coach, encoded)
            }.value
            var saved = prepared.2
            if let local = snapshot["coach-local"] { saved["coach-local"] = local }
            let changed = saved.filter { snapshot[$0.key] != $0.value }
            let removed = Set(snapshot.keys).subtracting(saved.keys)
            if !changed.isEmpty || !removed.isEmpty { try storage.write(changed, removing: removed) }
            records = saved
            log = prepared.0
            if let coach = prepared.1 { coachWorkspace = coach }
            else if snapshot["coach-local"] != nil { error = "Your chat history could not be read. Your training data is still available." }
            showOnboarding = snapshot.isEmpty && legacy == nil
            storageFailure = nil
        } catch {
            storageFailure = "Your workout database couldn’t open. Your original files have been kept. \(error.localizedDescription)"
            database = nil
            records = [:]
            #if WORKOUT_TEST
            TestLabState.shared.recordError(.storageUnavailable)
            #endif
        }
    }

    func refresh() {
        guard isReady, storageFailure == nil else { return }
        #if DEBUG
        if QualityLaunch.enabled { return }
        #endif
        let before = log.state.record
        var updated = log
        updated.reconcile(on: .now)
        let previousOverrides = updated.overrides().count
        updated.purgeOverrides(before: .now)
        if updated.state.record != before || updated.record != log.record || previousOverrides != updated.overrides().count { commit(updated) }
        publishSystem()
        scheduleCloudSync()
        google.schedule(log)
        refreshAISetSuggestionsIfNeeded()
    }

    @discardableResult
    func update(_ change: (inout TrainingLog) -> Void) -> Bool {
        var updated = log
        change(&updated)
        return commit(updated)
    }

    @discardableResult
    func restore(_ backup: TrainingLog) -> Bool {
        guard backup.isValid else { error = "This backup is invalid or requires a newer version."; return false }
        return commit(backup)
    }

    func scheduleCloudSync() {
        guard storageFailure == nil, cloudEnabled, CloudBackup.containerID != nil else { return }
        cloudTask?.cancel()
        cloudTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            await self?.syncNow()
        }
    }

    func cancelCloudSchedule() { cloudTask?.cancel() }

    func applyCloud(_ log: TrainingLog) -> Bool { commit(log, notifyCloud: false) }

    @discardableResult
    func commit(_ candidate: TrainingLog, notifyCloud: Bool = true, coach: CoachWorkspace? = nil,
                reportFailure: Bool = true) -> Bool {
        #if WORKOUT_TEST
        let testStart = ContinuousClock.now
        defer { TestLabState.shared.record(.save, since: testStart) }
        #endif
        let oldDeadline = log.restDeadline
        let notificationsWereEnabled = log.notificationEnabled
        let previousWorkout = log.visibleHistory.last?.id
        var updated = candidate
        updated.updateBuiltInPlan()
        updated.reconcile(on: .now)
        updated.record.touch()
        do {
            try updated.reconcileExerciseCatalog(previous: log)
            guard updated.isValid else { throw CocoaError(.fileWriteInvalidFileName) }
            try persist(updated, coach: coach)
            if let coach { coachWorkspace = coach }
            if let draft = workoutLoggerDraft { cachedLoggerDrafts[draft.workoutID] = draft }
            let existingDraftIDs = Set(updated.unfinishedWorkouts.map(\.id))
            cachedLoggerDrafts = cachedLoggerDrafts.filter { existingDraftIDs.contains($0.key) }
            if log.active?.id != updated.active?.id { workoutLoggerDraft = updated.active.flatMap { cachedLoggerDrafts[$0.id] } }
            let previousPrivacy = log.coachPrivacy ?? CoachPrivacy()
            let updatedPrivacy = updated.coachPrivacy ?? CoachPrivacy()
            if log.activeProvider?.id != updated.activeProvider?.id ||
                log.activeProvider?.model != updated.activeProvider?.model ||
                previousPrivacy.workouts != updatedPrivacy.workouts ||
                previousPrivacy.program != updatedPrivacy.program {
                cancelProgressionSuggestionRefresh()
            }
            log = updated
            publishSystem()
            if notifyCloud && !cloudBusy { scheduleCloudSync() }
            if oldDeadline != updated.restDeadline || notificationsWereEnabled != updated.notificationEnabled {
                updateRestNotification()
            }
            google.schedule(updated)
            if updated.healthEnabled, previousWorkout != updated.visibleHistory.last?.id,
               let last = updated.visibleHistory.last(where: { !$0.session.isRest }), !updated.healthSynced.contains(last.id) {
                Task { await syncHealthWorkout(last) }
            }
            return true
        } catch {
            if reportFailure { self.error = "Changes weren’t saved. \(error.localizedDescription)" }
            return false
        }
    }

    private func load() throws -> TrainingLog {
        try TrainingLogArchive.decode(records.mapValues(\.payload))
    }

    private func persist(_ data: TrainingLog, coach: CoachWorkspace? = nil) throws {
        guard let database else { throw CocoaError(.fileWriteNoPermission) }
        var saved = try TrainingLogArchive.encode(data).mapValues {
            WorkoutRow(updatedAt: $0.record.updatedAt, softDeleted: $0.record.isDeleted, payload: $0.payload)
        }

        if let coach {
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            saved["coach-local"] = WorkoutRow(updatedAt: .now, softDeleted: false, payload: try encoder.encode(coach))
        } else if let local = records["coach-local"] { saved["coach-local"] = local }
        let changed = saved.filter { records[$0.key] != $0.value }
        let removed = Set(records.keys).subtracting(saved.keys)
        if !changed.isEmpty || !removed.isEmpty { try database.write(changed, removing: removed) }
        records = saved
    }

    @discardableResult
    func saveCoach(_ change: (inout CoachWorkspace) -> Void) -> Bool {
        saveCoach(reportFailure: true, change)
    }

    @discardableResult
    func saveCoach(reportFailure: Bool, _ change: (inout CoachWorkspace) -> Void) -> Bool {
        guard let database else {
            if reportFailure { error = "Your local database is unavailable." }
            return false
        }
        var workspace = coachWorkspace
        change(&workspace)
        do {
            let data = try JSONEncoder().encode(workspace)
            let row = WorkoutRow(updatedAt: .now, softDeleted: false, payload: data)
            try database.write(["coach-local": row], removing: [])
            records["coach-local"] = row
            coachWorkspace = workspace
            return true
        } catch {
            if reportFailure { self.error = "The chat couldn’t be saved." }
            return false
        }
    }

    func applyProposal(message: CoachMessage) {
        do {
            var updated = log
            var workspace = coachWorkspace
            try workspace.applyProposal(messageID: message.id, to: &updated)
            if commit(updated, coach: workspace) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        } catch { self.error = error.localizedDescription }
    }

    func undoCoachChange() {
        do {
            var updated = log
            var workspace = coachWorkspace
            try workspace.undoProposal(in: &updated)
            if commit(updated, coach: workspace) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    func setRestNotifications(_ enabled: Bool) async -> Bool {
        if !enabled { return update { $0.notificationEnabled = false } }
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if granted { return update { $0.notificationEnabled = true } }
            recoveryIssue = .init(title: "Rest alerts are off",
                                  message: "Allow notifications in iOS Settings, then enable rest timer notifications again.",
                                  action: .settings)
        } catch {
            recoveryIssue = .init(title: "Couldn’t enable rest alerts",
                                  message: "The notification request failed. Try again.", action: .retryRestAlerts)
        }
        return false
    }

    private func updateRestNotification() {
        let center = UNUserNotificationCenter.current()
        let id = "workout-rest-complete"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard log.notificationEnabled, let deadline = log.restDeadline, deadline > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest complete"
        content.body = "You’re ready for your next set."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

@main
struct MyWorkoutApp: App {
    @Environment(\.scenePhase) private var scene
    @State private var store = WorkoutStore()
    @State private var didRefreshOnLaunch = false
    @Environment(\.openURL) private var openURL

    var body: some Scene {
        WindowGroup {
            Group {
                if !store.isReady {
                    ProgressView("Opening your workout log…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Palette.paper)
                } else if let failure = store.storageFailure {
                    StorageRecoveryView(store: store, failure: failure)
                        .modifier(QuickSetFeedbackInset(store: store))
                } else {
                    WorkoutHome(store: store)
                        .sheet(isPresented: $store.showOnboarding) { FirstRunOnboarding(store: store) }
                }
            }
                #if WORKOUT_TEST
                .modifier(TestLabHost(store: store))
                #endif
                .font(WorkoutDesign.font(.body))
                .tint(Palette.accent)
                .toggleStyle(TrainingToggleStyle())
                #if DEBUG
                .modifier(QualityAppearance())
                #endif
                .onOpenURL { url in
                    if url.scheme == "myworkout" { store.pendingLaunchURL = url }
                }
                .task { await store.bootstrap() }
                .task(id: store.isReady && store.storageFailure == nil) {
                    guard store.isReady, store.storageFailure == nil else { return }
                    #if DEBUG
                    if QualityLaunch.enabled { QualityLaunch.route(store); return }
                    #endif
                    store.refresh()
                    store.receiveWidgetCommands()
                    didRefreshOnLaunch = true
                }
                .onChange(of: scene) { _, phase in
                    #if DEBUG
                    if QualityLaunch.enabled { return }
                    #endif
                    if phase == .active, didRefreshOnLaunch, store.isReady, store.storageFailure == nil { store.refresh(); store.receiveWidgetCommands() }
                    if phase == .background, store.isReady, store.storageFailure == nil {
                        store.google.schedule(store.log, inBackground: true)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: WidgetBridge.commandReady)) { _ in
                    if store.isReady, store.storageFailure == nil { store.receiveWidgetCommands() }
                }
                .alert(store.recoveryIssue?.title ?? "Couldn’t complete action", isPresented: Binding(
                    get: { store.recoveryIssue != nil || store.error != nil },
                    set: { if !$0 { store.recoveryIssue = nil; store.error = nil } }
                )) {
                    if let issue = store.recoveryIssue {
                        Button(issue.actionTitle) {
                            switch issue.action {
                            case .settings:
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            case .retryRestAlerts: Task { await store.setRestNotifications(true) }
                            case .retryCloudSync: Task { await store.syncNow() }
                            }
                        }
                        Button("Cancel", role: .cancel) {}
                    } else {
                        Button("OK", role: .cancel) {}
                    }
                } message: {
                    Text(store.recoveryIssue?.message ?? store.error ?? "")
                }

        }
    }
}
#endif
