#if os(watchOS)
import Foundation
import SwiftUI
import Observation
@preconcurrency import WatchConnectivity

@MainActor
@Observable
final class WatchWorkoutState: NSObject, WCSessionDelegate {
    var snapshot = WorkoutSnapshot.empty
    var reps = 8
    var weight = 0.0
    var useWeight = false
    var rir = 2
    var pending = false
    var status = "Open the workout app on your iPhone to sync."

    func connect() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        receive(session.receivedApplicationContext["snapshot"] as? Data)
    }

    func start() { send(.init(action: .start, snapshot: snapshot)) }

    func logSet() {
        guard snapshot.liftID != nil, !pending else { return }
        send(.init(action: .quickSet, snapshot: snapshot, reps: reps,
                   weight: useWeight ? weight : nil, rir: rir))
    }

    private func send(_ command: WorkoutCommand) {
        guard WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(command) else {
            status = "Connect to your iPhone before logging."
            return
        }
        let session = WCSession.default
        pending = true
        status = session.isReachable ? "Sending to iPhone…" : "Queued for iPhone"
        // User-info transfers survive a temporary disconnect. The phone deduplicates this command UUID.
        session.transferUserInfo(["command": data])
        if session.isReachable { session.sendMessageData(data, replyHandler: nil, errorHandler: nil) }
    }

    private nonisolated func receive(_ data: Data?) {
        guard let data, let latest = try? JSONDecoder().decode(WorkoutSnapshot.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.apply(latest) }
    }

    private func apply(_ latest: WorkoutSnapshot) {
        let changed = latest.sessionID != snapshot.sessionID || latest.liftID != snapshot.liftID
            || latest.setNumber != snapshot.setNumber
        snapshot = latest
        if changed {
            reps = latest.reps ?? 8
            weight = latest.weight ?? 0
            useWeight = latest.weight != nil
            rir = 2
        }
        pending = false
        status = ""
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        receive(session.receivedApplicationContext["snapshot"] as? Data)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext["snapshot"] as? Data)
    }
}

@main
struct MyWorkoutWatchApp: App {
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
                                HStack {
                                    Image(systemName: "timer").accessibilityHidden(true)
                                    Text(timerInterval: start...end, countsDown: true).monospacedDigit()
                                }
                                .foregroundStyle(.orange)
                                .accessibilityLabel("Rest timer")
                            }
                            Stepper("\(workout.reps) reps", value: $workout.reps, in: 1...999)
                            Toggle("Track kg", isOn: $workout.useWeight)
                            if workout.useWeight {
                                Stepper("\(workout.weight.formatted()) kg", value: $workout.weight, in: 0...999, step: 0.5)
                            }
                            Stepper("\(workout.rir == 3 ? "3+" : String(workout.rir)) RIR", value: $workout.rir, in: 0...3)
                            Button("Log set", systemImage: "checkmark") { workout.logSet() }
                                .buttonStyle(.borderedProminent).disabled(workout.pending)
                        } else {
                            Text(workout.snapshot.headline).font(.headline)
                            if workout.snapshot.sessionID != nil {
                                Text("Finish on your iPhone to save the workout.").font(.caption)
                            } else if workout.snapshot.canStart {
                                Button("Start workout", systemImage: "play.fill") { workout.start() }
                                    .buttonStyle(.borderedProminent).disabled(workout.pending)
                            }
                        }
                        if !workout.status.isEmpty { Text(workout.status).font(.caption).foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, 5)
                }
                .navigationTitle("My Workout")
            }
            .task { workout.connect() }
        }
    }
}
#endif
