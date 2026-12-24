#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import WorkoutCore
import WorkoutSystem
@preconcurrency import WatchConnectivity

struct PhoneWorkoutIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WorkoutIntentsPackage.self] }
}

@MainActor
final class PhoneWatchBridge: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchBridge()
    weak var store: WorkoutStore?

    func connect(_ store: WorkoutStore) {
        guard WCSession.isSupported() else { return }
        if self.store === store, WCSession.default.activationState == .activated { return }
        self.store = store
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func publish(_ snapshot: WorkoutSnapshot) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(snapshot),
              WCSession.default.applicationContext["snapshot"] as? Data != data
                || WCSession.default.applicationContext["commandResults"] as? Bool != true else { return }
        try? WCSession.default.updateApplicationContext([
            "snapshot": data, "snapshotDate": Date.now, "commandResults": true
        ])
    }

    private func receive(_ command: WorkoutCommand) -> WorkoutCommandResult {
        let outcome = store?.accept(command, open: false) ?? .unavailable
        return WorkoutCommandResult(commandID: command.id, outcome: outcome,
                                    snapshot: store?.currentSystemSnapshot())
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor [weak self] in self?.store?.publishSystem() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        guard let command = try? JSONDecoder().decode(WorkoutCommand.self, from: messageData) else { return }
        Task { @MainActor [weak self] in _ = self?.store?.accept(command, open: false) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data,
                            replyHandler: @escaping @Sendable (Data) -> Void) {
        guard let command = try? JSONDecoder().decode(WorkoutCommand.self, from: messageData) else {
            replyHandler(Data())
            return
        }
        Task { @MainActor [weak self] in
            let result = self?.receive(command)
            replyHandler(result.flatMap { try? JSONEncoder().encode($0) } ?? Data())
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo["command"] as? Data,
              let command = try? JSONDecoder().decode(WorkoutCommand.self, from: data) else { return }
        let expectsResult = userInfo["commandResults"] as? Bool == true
        Task { @MainActor [weak self] in
            guard let result = self?.receive(command), expectsResult,
                  WCSession.default.activationState == .activated,
                  let encoded = try? JSONEncoder().encode(result) else { return }
            WCSession.default.transferUserInfo(["commandResult": encoded])
        }
    }
}

extension WorkoutStore {
    func connectWatch() {
        if NativeConfiguration.enabled { PhoneWatchBridge.shared.connect(self) }
    }

    func receiveWidgetCommands() {
        guard NativeConfiguration.enabled else { return }
        for command in WidgetBridge.pendingCommands() {
            if storageFailure != nil, command.action == .start { continue }
            let outcome = accept(command, open: true)
            if command.action == .quickSet {
                quickSetFeedback = WorkoutCommandFeedback(id: command.id, outcome: outcome)
                if outcome == .alreadyLogged || outcome == .refreshNeeded {
                    WidgetCenter.shared.reloadTimelines(ofKind: "MyWorkout.Next")
                }
            }
            WidgetBridge.complete(command)
        }
    }

    func accept(_ command: WorkoutCommand, open: Bool) -> WorkoutCommandResult.Outcome {
        guard NativeConfiguration.enabled, storageFailure == nil else { return .unavailable }
        let outcome: WorkoutCommandResult.Outcome
        switch command.action {
        case .start:
            guard abs(command.created.timeIntervalSinceNow) < 600 else { return .refreshNeeded }
            if log.active == nil, !update({ $0.advance(on: .now) }) { return .unavailable }
            outcome = log.active == nil ? .refreshNeeded : .started
        case .quickSet:
            let set = WorkingSet(reps: command.reps ?? 0, weight: command.weight, rir: command.rir, id: command.id)
            var updated = log
            switch updated.recordQuickSet(set, sessionID: command.sessionID, exerciseID: command.liftID,
                                          expectedSet: command.expectedSet, issuedAt: command.created,
                                          targetRevision: command.targetRevision, at: .now) {
            case .recorded: outcome = commit(updated, reportFailure: false) ? .saved : .unavailable
            case .alreadyLogged: outcome = .alreadyLogged
            case .refreshNeeded: outcome = .refreshNeeded
            }
        }
        if open, log.active != nil { openLogger = true }
        return outcome
    }

    func currentSystemSnapshot() -> WorkoutSnapshot? {
        guard NativeConfiguration.enabled, storageFailure == nil else { return nil }
        return snapshot(on: .now, log: log)
    }

    func publishSystem() {
        guard NativeConfiguration.enabled else { return }
        let now = Date.now
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let display = snapshot(on: now, log: log)
        var forecast = log
        let upcoming = (1...7).compactMap { offset -> WorkoutDaySnapshot? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            forecast.reconcile(on: date)
            return WorkoutDaySnapshot(date: date, snapshot: snapshot(on: date, log: forecast))
        }
        if WidgetBridge.publish([WorkoutDaySnapshot(date: today, snapshot: display)] + upcoming) {
            WidgetCenter.shared.reloadTimelines(ofKind: "MyWorkout.Next")
        }
        PhoneWatchBridge.shared.publish(display)
        synchronizeActivity(display)
    }

    private func snapshot(on now: Date, log: TrainingLog) -> WorkoutSnapshot {
        let step = log.scheduledStep(on: now)
        let session = log.active?.session ?? log.program.steps[step]
        let lift = log.active.flatMap { entry in
            entry.recommendedNextExercise
        }
        let done = lift.flatMap { log.active?.workingSets(for: $0).count }
        let target = lift.flatMap { exercise -> SetTargets? in
            guard let entry = log.active else { return nil }
            let targets = log.progression(for: exercise, in: entry, deload: entry.isDeload).targets
            return done.flatMap { targets.indices.contains($0) ? targets[$0] : nil }
        }
        let profile = log.selectedEquipmentProfile
        var attainable = target?.weight
        var quickLogAllowed = target?.loadUnavailable != true
        if let lift {
            if ExerciseEquipment.compatibility(lift, profile: profile) == .unavailable { quickLogAllowed = false }
            if let weight = target?.weight, let inventory = profile?.loadInventory, let category = ExerciseEquipment.required(for: lift) {
                attainable = inventory.achievable(weight, equipment: category)
                if attainable == nil { quickLogAllowed = false }
            }
        }
        let deadline = log.restDeadline
        return WorkoutSnapshot(headline: log.active != nil ? session.name : (log.isClosed(on: now) ? "Gym closed" : (log.isPaused(on: now) ? "Extra rest" : session.name)),
                                      step: min(log.active?.step ?? step, log.program.steps.count - 1) + 1,
                                      totalSteps: log.program.steps.count, lastSession: log.state.lastCompletedDate,
                                      streak: log.streak(on: now), canStart: log.canAdvance(on: now),
                                      sessionID: log.active?.id, liftID: lift?.id, exercise: lift?.name,
                                      setNumber: done.map { $0 + 1 }, sets: lift?.sets,
                                      reps: quickLogAllowed ? target?.reps : nil, weight: quickLogAllowed ? attainable : nil,
                                      restFrom: deadline.map { $0.addingTimeInterval(-900) }, restUntil: deadline,
                                      targetRevision: lift.flatMap { log.active?.quickSetTargetRevision(for: $0) })
    }

    private func synchronizeActivity(_ snapshot: WorkoutSnapshot) {
        activityTask?.cancel()
        activityTask = Task { await Self.updateActivity(snapshot) }
    }

    @concurrent
    private static func updateActivity(_ snapshot: WorkoutSnapshot) async {
        let id = snapshot.sessionID
        for activity in Activity<WorkoutActivityAttributes>.activities where activity.attributes.workoutID != id {
            guard !Task.isCancelled else { return }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard !Task.isCancelled, let id, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let set = snapshot.setNumber.map { number in
            let position = "Set \(number) of \(snapshot.sets ?? number)"
            guard let reps = snapshot.reps else { return position + " · Review on iPhone" }
            let load = snapshot.weight.map { " · \($0.formatted()) kg" } ?? ""
            return position + " · \(reps) reps" + load
        } ?? "Ready to finish"
        let state = WorkoutActivityAttributes.ContentState(exercise: snapshot.exercise ?? snapshot.headline,
                                                           displaySet: set, restFrom: snapshot.restFrom, restUntil: snapshot.restUntil)
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = Activity<WorkoutActivityAttributes>.activities.first(where: { $0.attributes.workoutID == id }) {
            await activity.update(content)
        } else {
            _ = try? Activity.request(attributes: WorkoutActivityAttributes(workoutID: id, title: snapshot.headline),
                                      content: content, pushType: nil)
        }
    }
}

struct WorkoutCommandFeedback: Identifiable {
    let id: UUID
    let outcome: WorkoutCommandResult.Outcome

    var message: String {
        if outcome == .unavailable { return "Couldn’t save the set. Check the workout and try again." }
        return outcome.message
    }
}

struct QuickSetFeedbackInset: ViewModifier {
    let store: WorkoutStore
    @Environment(\.scenePhase) private var scene

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if let feedback = store.quickSetFeedback {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Label(feedback.message, systemImage: feedback.outcome.symbol)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        store.quickSetFeedback = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss set status")
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .background(.regularMaterial)
                .task(id: scene == .active ? feedback.id : nil) {
                    guard scene == .active, store.announcedQuickSetFeedbackID != feedback.id,
                          store.quickSetFeedback?.id == feedback.id else { return }
                    store.announcedQuickSetFeedbackID = feedback.id
                    WorkoutAccessibility.announce(feedback.message)
                }
            }
        }
    }
}
#endif
