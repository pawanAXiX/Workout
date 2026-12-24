#if os(watchOS)
import Foundation
import SwiftUI
import Observation
@preconcurrency import WatchConnectivity

@MainActor
@Observable
final class WatchWorkoutState: NSObject, WCSessionDelegate {
    private static let queuedCommandKey = "myWorkout.watchQueuedCommand"

    var snapshot = WorkoutSnapshot.empty
    var reps = 8
    var weight = 0.0
    var useWeight = false
    private(set) var status: String?
    private(set) var result: WorkoutCommandResult.Outcome?
    private(set) var hasSnapshot = false
    private(set) var canRetry = false
    private var pendingCommand: WorkoutCommand?
    private var waitsForResult = false
    private var snapshotDate = Date.distantPast
    var pending: Bool { pendingCommand != nil }
    var canStopWaiting: Bool { canRetry && !waitsForResult && pendingCommand?.action == .start }

    func connect() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        if pendingCommand == nil, let data = UserDefaults.standard.data(forKey: Self.queuedCommandKey),
           let queued = try? JSONDecoder().decode(WorkoutCommand.self, from: data) {
            pendingCommand = queued
            waitsForResult = session.receivedApplicationContext["commandResults"] as? Bool == true
            canRetry = true
            status = "Queued. Open My Workout on your iPhone to sync."
        }
        receive(session.receivedApplicationContext)
    }

    func start() { send(.init(action: .start, snapshot: snapshot)) }

    func logSet() {
        guard snapshot.liftID != nil, snapshot.setNumber != nil else { return }
        send(.init(action: .quickSet, snapshot: snapshot, reps: reps,
                   weight: useWeight ? weight : nil))
    }

    func retry() {
        guard canRetry, let command = pendingCommand, let data = try? JSONEncoder().encode(command) else { return }
        guard WCSession.default.activationState == .activated else {
            status = "Open My Workout on your iPhone, then try again."
            return
        }
        transmit(command, data: data)
    }

    func stopWaiting() {
        guard canStopWaiting else { return }
        finishPending()
        status = "Your iPhone may still start the workout if the request is on its way."
    }

    private func send(_ command: WorkoutCommand) {
        guard !pending else { return }
        result = nil
        guard WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(command) else {
            status = "Connect to your iPhone before logging."
            return
        }
        pendingCommand = command
        transmit(command, data: data)
    }

    private func transmit(_ command: WorkoutCommand, data: Data) {
        let session = WCSession.default
        waitsForResult = session.receivedApplicationContext["commandResults"] as? Bool == true
        canRetry = false
        status = session.isReachable ? "Sending to iPhone…" : "Queued for iPhone"

        if !waitsForResult {
            // Always request a receipt on the queued path. Older companions ignore that flag.
            enqueue(command, data: data)
            if session.isReachable { session.sendMessageData(data, replyHandler: nil, errorHandler: nil) }
        } else if session.isReachable {
            session.sendMessageData(data) { [weak self] replyData in
                if let reply = try? JSONDecoder().decode(WorkoutCommandResult.self, from: replyData) {
                    Task { @MainActor [weak self] in self?.apply(reply) }
                } else {
                    Task { @MainActor [weak self] in self?.enqueue(command, data: data) }
                }
            } errorHandler: { [weak self] _ in
                Task { @MainActor [weak self] in self?.enqueue(command, data: data) }
            }
        } else {
            enqueue(command, data: data)
        }
    }

    private func enqueue(_ command: WorkoutCommand, data: Data) {
        guard pendingCommand?.id == command.id else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            finishPending()
            status = "Couldn’t reach your iPhone. Try again."
            return
        }
        UserDefaults.standard.set(data, forKey: Self.queuedCommandKey)
        canRetry = true
        status = "Queued. Open My Workout on your iPhone to sync."
        if session.outstandingUserInfoTransfers.contains(where: {
            $0.userInfo["commandID"] as? String == command.id.uuidString
        }) { return }
        session.transferUserInfo([
            "command": data, "commandID": command.id.uuidString, "commandResults": true
        ])
    }

    private func finishPending() {
        pendingCommand = nil
        waitsForResult = false
        canRetry = false
        UserDefaults.standard.removeObject(forKey: Self.queuedCommandKey)
    }

    private nonisolated func receive(_ context: [String: Any]) {
        guard let data = context["snapshot"] as? Data,
              let latest = try? JSONDecoder().decode(WorkoutSnapshot.self, from: data) else { return }
        let date = context["snapshotDate"] as? Date ?? .distantPast
        let supportsResults = context["commandResults"] as? Bool == true
        Task { @MainActor [weak self] in
            guard let self else { return }
            if supportsResults, self.pending { self.waitsForResult = true }
            self.apply(latest, date: date)
        }
    }

    private func apply(_ latest: WorkoutSnapshot, date: Date) {
        guard date >= snapshotDate else { return }
        snapshotDate = date
        hasSnapshot = true
        let changed = latest.sessionID != snapshot.sessionID || latest.liftID != snapshot.liftID
            || latest.setNumber != snapshot.setNumber
        let targetUpdated = changed || latest.targetRevision != snapshot.targetRevision
        snapshot = latest
        if targetUpdated {
            reps = latest.reps ?? 8
            weight = latest.weight ?? 0
            useWeight = latest.weight != nil
        }
        if changed, pending, !waitsForResult {
            finishPending()
            status = nil
        }
    }

    private func apply(_ reply: WorkoutCommandResult) {
        guard pendingCommand?.id == reply.commandID else { return }
        if let latest = reply.snapshot { apply(latest, date: reply.snapshotDate) }
        finishPending()
        status = nil
        result = reply.outcome
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        receive(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo["commandResult"] as? Data,
              let reply = try? JSONDecoder().decode(WorkoutCommandResult.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.apply(reply) }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer,
                            error: (any Error)?) {
        guard error != nil, let data = userInfoTransfer.userInfo["command"] as? Data,
              let command = try? JSONDecoder().decode(WorkoutCommand.self, from: data) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.pendingCommand?.id == command.id else { return }
            self.finishPending()
            self.status = "Couldn’t reach your iPhone. Try again."
        }
    }
}

@main
struct MyWorkoutWatchApp: App {
    private let accent = Color(red: 50.0 / 255, green: 149.0 / 255, blue: 1)
    @State private var workout = WatchWorkoutState()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        if let lift = workout.snapshot.exercise {
                            Text(lift).font(.headline).accessibilityAddTraits(.isHeader)
                            if let set = workout.snapshot.setNumber, let total = workout.snapshot.sets {
                                Text("Set \(set) of \(total)").font(.caption).foregroundStyle(.secondary)
                            }
                            if let start = workout.snapshot.restFrom, let end = workout.snapshot.restUntil, start < end {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Rest timer").font(.caption2).foregroundStyle(.secondary)
                                    Text(timerInterval: start...end, countsDown: true)
                                        .font(.title2.monospacedDigit())
                                }
                                .accessibilityElement(children: .combine)
                            }
                            if workout.snapshot.reps != nil {
                            Stepper("\(workout.reps) reps", value: $workout.reps, in: 1...999)
                            Toggle("Log weight", isOn: $workout.useWeight)
                            if workout.useWeight {
                                Stepper("\(workout.weight.formatted()) kg", value: $workout.weight, in: 0...999, step: 0.5)
                            }
                            Button("Log set", systemImage: "checkmark") { workout.logSet() }
                                .buttonStyle(.borderedProminent)
                                .buttonBorderShape(.capsule)
                                .disabled(workout.pending)
                            } else {
                                Text("Review the set and equipment on your iPhone.").font(.caption)
                            }
                        } else {
                            Text(workout.snapshot.headline).font(.headline)
                            if workout.snapshot.sessionID != nil {
                                Text("Finish on your iPhone to save the workout.").font(.caption)
                            } else if workout.snapshot.canStart {
                                Button("Start workout", systemImage: "play.fill") { workout.start() }
                                    .buttonStyle(.borderedProminent)
                                    .buttonBorderShape(.capsule)
                                    .disabled(workout.pending)
                            }
                        }
                        if let result = workout.result {
                            Label(result.message, systemImage: result.symbol)
                                .font(.caption)
                                .padding(.vertical, 6)
                        } else if let status = workout.status {
                            Text(status).font(.caption).foregroundStyle(.secondary)
                        } else if !workout.hasSnapshot {
                            Text("Open the workout app on your iPhone to sync.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if workout.canRetry {
                            Button("Retry", systemImage: "arrow.clockwise") { workout.retry() }
                                .buttonStyle(.bordered)
                        }
                        if workout.canStopWaiting {
                            Button("Stop waiting") { workout.stopWaiting() }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 5)
                }
                .navigationTitle("My Workout")
            }
            .tint(accent)
            .task { workout.connect() }
            .onChange(of: workout.result) { _, outcome in
                if let outcome { AccessibilityNotification.Announcement(outcome.message).post() }
            }
        }
    }
}
#endif
