#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

package enum WidgetBridge {
    #if WORKOUT_TEST
    package static let group = "group.com.myworkout.traininglog.test"
    package static let commandReady = Notification.Name("myWorkoutTestCommandReady")
    #else
    package static let group = "group.com.myworkout.traininglog"
    package static let commandReady = Notification.Name("myWorkoutWidgetCommandReady")
    #endif

    private static var dataDirectory: URL? {
        #if WORKOUT_TEST
        // App Intents can run without the app UI. Even if invoked accidentally,
        // a test intent must never read or enqueue in the real app's group.
        nil
        #else
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        #endif
    }

    package static func timeline() -> [WorkoutDaySnapshot] {
        guard let url = dataDirectory?.appendingPathComponent("snapshot.json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WorkoutDaySnapshot].self, from: data)) ?? []
    }

    package static func snapshot() -> WorkoutSnapshot? {
        timeline().last { $0.date <= .now }?.snapshot
    }

    package static func publish(_ days: [WorkoutDaySnapshot]) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let url = dataDirectory?.appendingPathComponent("snapshot.json"),
              let data = try? encoder.encode(days),
              (try? Data(contentsOf: url)) != data else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    @discardableResult
    package static func enqueue(_ command: WorkoutCommand) -> Bool {
        guard let path = commandPath(for: command.id), let data = try? JSONEncoder().encode(command),
              (try? data.write(to: path, options: .atomic)) != nil else { return false }
        NotificationCenter.default.post(name: Self.commandReady, object: nil)
        return true
    }

    package static func pendingCommands() -> [WorkoutCommand] {
        guard let directory = dataDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.lastPathComponent.hasPrefix("command-") && $0.pathExtension == "json" }.compactMap { path in
            guard let data = try? Data(contentsOf: path) else { return nil }
            if let command = try? JSONDecoder().decode(WorkoutCommand.self, from: data),
               commandPath(for: command.id)?.lastPathComponent == path.lastPathComponent { return command }
            try? FileManager.default.removeItem(at: path)
            return nil
        }.sorted { $0.created < $1.created }
    }

    package static func complete(_ command: WorkoutCommand) {
        if let path = commandPath(for: command.id) { try? FileManager.default.removeItem(at: path) }
    }

    private static func commandPath(for id: UUID) -> URL? {
        dataDirectory?.appendingPathComponent("command-\(id.uuidString).json")
    }
}

package struct WorkoutIntentsPackage: AppIntentsPackage {}

package struct StartWorkoutIntent: AppIntent {
    package static let title: LocalizedStringResource = "Start next workout"
    package static let openAppWhenRun = true
    #if WORKOUT_TEST
    package static let isDiscoverable = false
    #endif
    package init() {}

    package func perform() async throws -> some IntentResult {
        WidgetBridge.enqueue(.init(action: .start, snapshot: WidgetBridge.snapshot() ?? .empty))
        return .result()
    }
}

package struct QuickSetIntent: AppIntent {
    private struct HandoffFailure: LocalizedError {
        var errorDescription: String? { "Couldn’t send the set. Open My Workout to log it." }
    }

    package static let title: LocalizedStringResource = "Log suggested set"
    package static let openAppWhenRun = true
    #if WORKOUT_TEST
    package static let isDiscoverable = false
    #endif
    @Parameter(title: "Workout") package var workout: String
    @Parameter(title: "Exercise") package var exercise: String
    @Parameter(title: "Set") package var setNumber: Int
    @Parameter(title: "Suggested reps") package var suggestedReps: Int?
    @Parameter(title: "Suggested weight") package var suggestedWeight: Double?
    @Parameter(title: "Set revision") package var targetRevision: Date?

    package init() {}
    package init(snapshot: WorkoutSnapshot) {
        workout = snapshot.sessionID?.uuidString ?? ""
        exercise = snapshot.liftID ?? ""
        setNumber = snapshot.setNumber ?? 0
        suggestedReps = snapshot.reps
        suggestedWeight = snapshot.weight
        targetRevision = snapshot.targetRevision
    }

    @MainActor
    package func perform() async throws -> some IntentResult {
        let sessionID = UUID(uuidString: workout)
        let current = WidgetBridge.snapshot()
        // Older WidgetKit timelines carry only the target coordinates.
        let matching = current.flatMap {
            $0.sessionID == sessionID && $0.liftID == exercise && $0.setNumber == setNumber ? $0 : nil
        }
        let command = WorkoutCommand(action: .quickSet, sessionID: sessionID, liftID: exercise,
                                     expectedSet: setNumber, reps: suggestedReps ?? matching?.reps,
                                     weight: suggestedReps == nil ? matching?.weight : suggestedWeight,
                                     targetRevision: targetRevision)
        guard WidgetBridge.enqueue(command) else { throw HandoffFailure() }
        return .result()
    }
}

package struct WorkoutActivityAttributes: ActivityAttributes {
    package struct ContentState: Codable, Hashable {
        package let exercise: String
        package let displaySet: String
        package let restFrom: Date?
        package let restUntil: Date?

        package init(exercise: String, displaySet: String, restFrom: Date?, restUntil: Date?) {
            self.exercise = exercise
            self.displaySet = displaySet
            self.restFrom = restFrom
            self.restUntil = restUntil
        }
    }

    package let workoutID: UUID
    package let title: String
    package init(workoutID: UUID, title: String) { self.workoutID = workoutID; self.title = title }
}
#endif
