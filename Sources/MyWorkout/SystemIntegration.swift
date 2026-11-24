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
        self.store = store
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func publish(_ snapshot: WorkoutSnapshot) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(snapshot),
              WCSession.default.applicationContext["snapshot"] as? Data != data else { return }
        try? WCSession.default.updateApplicationContext(["snapshot": data])
    }

    private nonisolated func accept(_ data: Data?) {
        guard let data, let command = try? JSONDecoder().decode(WorkoutCommand.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.store?.accept(command, open: false) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor [weak self] in self?.store?.publishSystem() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) { accept(messageData) }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) { accept(userInfo["command"] as? Data) }
}

extension WorkoutStore {
    func connectWatch() {
        if NativeConfiguration.enabled { PhoneWatchBridge.shared.connect(self) }
    }

    func receiveWidgetCommands() {
        guard NativeConfiguration.enabled else { return }
        for command in WidgetBridge.dequeue() { accept(command, open: true) }
    }

    func accept(_ command: WorkoutCommand, open: Bool) {
        switch command.action {
        case .start:
            guard abs(command.created.timeIntervalSinceNow) < 600 else { return }
            if log.active == nil { update { $0.advance(on: .now) } }
        case .quickSet:
            guard let active = log.active, active.id == command.sessionID,
                  let lift = active.session.exercises.first(where: { $0.id == command.liftID }),
                  command.expectedSet.map({ active.workingSets(for: lift).count + 1 == $0 }) ?? true,
                  let reps = command.reps else { return }
            let set = WorkingSet(reps: reps, weight: command.weight, rir: command.rir, id: command.id)
            update { $0.record(set, for: lift.id, at: .now) }
        }
        if open, log.active != nil { openLogger = true }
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
            entry.session.exercises.first { entry.workingSets(for: $0).count < $0.sets }
        }
        let done = lift.flatMap { log.active?.workingSets(for: $0).count }
        let target = lift.flatMap { exercise in
            let targets = log.progression(for: exercise, deload: log.active?.isDeload == true).targets
            return done.flatMap { targets.indices.contains($0) ? targets[$0] : nil }
        }
        let deadline = log.restDeadline
        return WorkoutSnapshot(headline: log.active != nil ? session.name : (log.isClosed(on: now) ? "Gym closed" : (log.isPaused(on: now) ? "Extra rest" : session.name)),
                                      step: min(log.active?.step ?? step, log.program.steps.count - 1) + 1,
                                      totalSteps: log.program.steps.count, lastSession: log.state.lastCompletedDate,
                                      streak: log.streak(on: now), canStart: log.canAdvance(on: now),
                                      sessionID: log.active?.id, liftID: lift?.id, exercise: lift?.name,
                                      setNumber: done.map { $0 + 1 }, sets: lift?.sets,
                                      reps: target?.reps, weight: target?.weight,
                                      restFrom: deadline.map { $0.addingTimeInterval(-900) }, restUntil: deadline)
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
        let set = snapshot.setNumber.map { "Set \($0) of \(snapshot.sets ?? $0)" } ?? "Ready to finish"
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
#endif
