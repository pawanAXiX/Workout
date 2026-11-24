#if os(iOS)
import WorkoutCore
import WorkoutSystem
import Observation
import SwiftUI
import UserNotifications

private struct StoreIndex: Codable {
    var dayPlanOverrides: [DayPlanOverride]?
    var nutritionEntries: [NutritionEntry]?
    var dailyCalorieTarget: Int?
    var aiProviders: [AIProvider]?
    var coachPrivacy: CoachPrivacy?
    var coachReferences: [CoachReference]?
    var settings: ProjectionSettings?
    var version: Int
    var record: Record
    var programs: [UUID]
    var states: [UUID]
    var selected: UUID
    var history: [UUID]
    var active: UUID?
    var restDeadline: Date?
    var metrics: [UUID]
    var notifications: Bool
    var health: Bool
    var healthSynced: Set<UUID>

    init(_ log: TrainingLog) {
        dayPlanOverrides = log.dayPlanOverrides
        nutritionEntries = log.nutritionEntries
        dailyCalorieTarget = log.dailyCalorieTarget
        aiProviders = log.aiProviders
        coachPrivacy = log.coachPrivacy
        coachReferences = log.coachReferences
        settings = log.settings
        version = log.formatVersion
        record = log.record
        programs = log.programs.map(\.id)
        states = Array(log.states.keys).sorted { $0.uuidString < $1.uuidString }
        selected = log.selectedProgramID
        history = log.history.map(\.id)
        active = log.active?.id
        restDeadline = log.restDeadline
        metrics = log.metrics.map(\.id)
        notifications = log.notificationEnabled
        health = log.healthEnabled
        healthSynced = log.healthSynced
    }
}

@MainActor
@Observable
final class WorkoutStore {
    private(set) var log: TrainingLog
    private(set) var coachWorkspace = CoachWorkspace()
    var google = GoogleBackupController()
    var error: String?
    var openLogger = false
    var cloudBusy = false
    var cloudStatus: String?
    var cloudEnabled = UserDefaults.standard.bool(forKey: "workout-cloud-sync") {
        didSet { UserDefaults.standard.set(cloudEnabled, forKey: "workout-cloud-sync") }
    }
    @ObservationIgnored var activityTask: Task<Void, Never>?
    @ObservationIgnored private var cloudTask: Task<Void, Never>?
    @ObservationIgnored private var database: (any WorkoutDatabase)?
    @ObservationIgnored private var records: [String: WorkoutRow] = [:]

    init() {
        log = TrainingLog()
        do {
            let storage = try openWorkoutDatabase()
            database = storage
            records = try storage.read()
            if let savedCoach = records["coach-local"] {
                if let decoded = try? JSONDecoder().decode(CoachWorkspace.self, from: savedCoach.payload) { coachWorkspace = decoded }
                else { error = "Your chat history could not be read. Your training data is still available." }
            }
            if records["index"] != nil {
                log = try load()
                if log.updateBuiltInPlan() { try persist(log) }
            } else {
                if let legacy = UserDefaults.standard.data(forKey: "workout-log-v1") {
                    log = try TrainingLog.migrate(legacy)
                }
                try persist(log)
            }
        } catch {
            self.error = "Your workout database couldn’t open. Close and reopen the app before logging changes. \(error.localizedDescription)"
            database = nil
        }
    }

    func refresh() {
        let before = log.state.record
        var updated = log
        updated.reconcile(on: .now)
        let previousOverrides = updated.overrides().count
        updated.purgeOverrides(before: .now)
        if updated.state.record != before || previousOverrides != updated.overrides().count { commit(updated) }
        publishSystem()
        scheduleCloudSync()
        google.schedule(log)
    }

    @discardableResult
    func update(_ change: (inout TrainingLog) -> Void) -> Bool {
        var updated = log
        change(&updated)
        return commit(updated)
    }

    func restore(_ backup: TrainingLog) {
        guard backup.isValid else { error = "This backup is invalid or requires a newer version."; return }
        commit(backup)
    }

    func scheduleCloudSync() {
        guard cloudEnabled, CloudBackup.containerID != nil else { return }
        cloudTask?.cancel()
        cloudTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            await self?.syncNow()
        }
    }

    func cancelCloudSchedule() { cloudTask?.cancel() }

    func applyCloud(_ log: TrainingLog) { commit(log, notifyCloud: false) }

    @discardableResult
    private func commit(_ candidate: TrainingLog, notifyCloud: Bool = true, coach: CoachWorkspace? = nil) -> Bool {
        let oldDeadline = log.restDeadline
        let notificationsWereEnabled = log.notificationEnabled
        let previousWorkout = log.visibleHistory.last?.id
        var updated = candidate
        updated.updateBuiltInPlan()
        updated.reconcile(on: .now)
        updated.record.touch()
        do {
            try persist(updated, coach: coach)
            if let coach { coachWorkspace = coach }
            log = updated
            publishSystem()
            if notifyCloud && !cloudBusy { scheduleCloudSync() }
            if oldDeadline != updated.restDeadline || notificationsWereEnabled != updated.notificationEnabled {
                updateRestNotification()
            }
            if previousWorkout != updated.visibleHistory.last?.id { google.schedule(updated) }
            if updated.healthEnabled, previousWorkout != updated.visibleHistory.last?.id,
               let last = updated.visibleHistory.last(where: { !$0.session.isRest }), !updated.healthSynced.contains(last.id) {
                Task { await syncHealthWorkout(last) }
            }
            return true
        } catch {
            self.error = "Changes weren’t saved. \(error.localizedDescription)"
            return false
        }
    }

    private func load() throws -> TrainingLog {
        func decode<T: Decodable>(_ key: String) throws -> T {
            guard let row = records[key] else { throw CocoaError(.fileReadCorruptFile) }
            return try JSONDecoder().decode(T.self, from: row.payload)
        }

        let index: StoreIndex = try decode("index")
        let programs: [Program] = try index.programs.map { try decode("program:\($0)") }
        guard let first = programs.first else { throw CocoaError(.fileReadCorruptFile) }
        var loaded = TrainingLog(program: first)
        loaded.dayPlanOverrides = index.dayPlanOverrides
        loaded.nutritionEntries = index.nutritionEntries
        loaded.dailyCalorieTarget = index.dailyCalorieTarget
        loaded.aiProviders = index.aiProviders
        loaded.coachPrivacy = index.coachPrivacy
        loaded.coachReferences = index.coachReferences
        loaded.settings = index.settings
        loaded.formatVersion = index.version
        loaded.record = index.record
        loaded.programs = programs
        loaded.states = try Dictionary(uniqueKeysWithValues: index.states.map { ($0, try decode("state:\($0)") as ProgramState) })
        loaded.selectedProgramID = index.selected
        loaded.history = try index.history.map { try decode("workout:\($0)") }
        loaded.active = try index.active.map { try decode("workout:\($0)") }
        loaded.restDeadline = index.restDeadline
        loaded.metrics = try index.metrics.map { try decode("metric:\($0)") }
        loaded.notificationEnabled = index.notifications
        loaded.healthEnabled = index.health
        loaded.healthSynced = index.healthSynced
        guard loaded.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return loaded
    }

    private func persist(_ data: TrainingLog, coach: CoachWorkspace? = nil) throws {
        guard let database else { throw CocoaError(.fileWriteNoPermission) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var saved: [String: WorkoutRow] = [:]

        func row<T: Encodable>(_ key: String, _ record: Record, _ value: T) throws {
            saved[key] = WorkoutRow(updatedAt: record.updatedAt, softDeleted: record.isDeleted,
                                    payload: try encoder.encode(value))
        }

        try row("index", data.record, StoreIndex(data))
        for program in data.programs { try row("program:\(program.id)", program.record, program) }
        for (id, state) in data.states { try row("state:\(id)", state.record, state) }
        for entry in data.history { try row("workout:\(entry.id)", entry.record, entry) }
        if let active = data.active { try row("workout:\(active.id)", active.record, active) }
        for metric in data.metrics { try row("metric:\(metric.id)", metric.record, metric) }

        if let coach {
            saved["coach-local"] = WorkoutRow(updatedAt: .now, softDeleted: false, payload: try encoder.encode(coach))
        } else if let local = records["coach-local"] { saved["coach-local"] = local }
        let changed = saved.filter { records[$0.key] != $0.value }
        let removed = Set(records.keys).subtracting(saved.keys)
        try database.write(changed, removing: removed)
        records = saved
    }

    @discardableResult
    func saveCoach(_ change: (inout CoachWorkspace) -> Void) -> Bool {
        guard let database else { error = "Your local database is unavailable."; return false }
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
            self.error = "The chat couldn’t be saved."
            return false
        }
    }

    func applyProposal(message: CoachMessage) {
        guard log.active == nil else { error = "Finish or discard your workout first."; return }
        guard let stored = coachWorkspace.conversations.flatMap(\.messages).first(where: { $0.id == message.id }),
              stored.proposalStatus != "applied", stored.proposalStatus != "dismissed",
              let proposal = stored.proposal else { return }
        do {
            let original = log.program
            let edited = try ProgramChanges.applying(proposal, to: original)
            var updated = log
            updated.saveProgram(edited)
            var workspace = coachWorkspace
            workspace.lastProgramSnapshot = original
            workspace.lastAppliedMessageID = stored.id
            workspace.lastAppliedProgramRevision = updated.program.record.updatedAt
            var changed = stored
            changed.proposalStatus = "applied"
            workspace.updateMessage(changed)
            if commit(updated, coach: workspace) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        } catch { self.error = error.localizedDescription }
    }

    func undoCoachChange() {
        guard log.active == nil else { error = "Finish or discard your workout first."; return }
        guard let snapshot = coachWorkspace.lastProgramSnapshot,
              snapshot.id == log.program.id else { error = "Switch to the changed program to undo."; return }
        guard coachWorkspace.lastAppliedProgramRevision == log.program.record.updatedAt else {
            error = "The program has been edited since this suggestion. Undo would overwrite those edits."; return
        }
        var updated = log
        // Restore the exact program snapshot while retaining the existing cycle state.
        guard let index = updated.programs.firstIndex(where: { $0.id == snapshot.id }) else { return }
        updated.programs[index] = snapshot
        var workspace = coachWorkspace
        if let id = workspace.lastAppliedMessageID,
           var message = workspace.conversations.flatMap(\.messages).first(where: { $0.id == id }) {
            message.proposalStatus = "dismissed"
            workspace.updateMessage(message)
        }
        workspace.lastProgramSnapshot = nil
        workspace.lastAppliedMessageID = nil
        workspace.lastAppliedProgramRevision = nil
        if commit(updated, coach: workspace) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    func enableRestNotifications() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if granted { update { $0.notificationEnabled = true } }
            else { error = "Rest alerts are turned off in iOS notification settings." }
        } catch { self.error = error.localizedDescription }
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

    var body: some Scene {
        WindowGroup {
            WorkoutHome(store: store)
                .tint(Palette.ink)
                .task { store.refresh(); store.connectWatch(); store.receiveWidgetCommands() }
                .onChange(of: scene) { _, phase in if phase == .active { store.refresh(); store.receiveWidgetCommands() }
                    if phase == .background { store.google.schedule(store.log, inBackground: true) } }
                .onReceive(NotificationCenter.default.publisher(for: WidgetBridge.commandReady)) { _ in
                    store.receiveWidgetCommands()
                }
                .alert("My Workout", isPresented: Binding(
                    get: { store.error != nil },
                    set: { if !$0 { store.error = nil } }
                )) {
                    Button("OK", role: .cancel) { store.error = nil }
                } message: {
                    Text(store.error ?? "")
                }
        }
    }
}
#endif
