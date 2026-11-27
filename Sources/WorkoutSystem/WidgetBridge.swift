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

    package static func enqueue(_ command: WorkoutCommand) {
        guard let directory = dataDirectory, let data = try? JSONEncoder().encode(command) else { return }
        let path = directory.appendingPathComponent("command-\(command.id.uuidString).json")
        if (try? data.write(to: path, options: .atomic)) != nil {
            NotificationCenter.default.post(name: Self.commandReady, object: nil)
        }
    }

    package static func dequeue() -> [WorkoutCommand] {
        guard let directory = dataDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.lastPathComponent.hasPrefix("command-") }.compactMap { path in
            defer { try? FileManager.default.removeItem(at: path) }
            guard let data = try? Data(contentsOf: path) else { return nil }
            return try? JSONDecoder().decode(WorkoutCommand.self, from: data)
        }.sorted { $0.created < $1.created }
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
    package static let title: LocalizedStringResource = "Log suggested set"
    package static let openAppWhenRun = true
    #if WORKOUT_TEST
    package static let isDiscoverable = false
    #endif
    @Parameter(title: "Workout") package var workout: String
    @Parameter(title: "Exercise") package var exercise: String
    @Parameter(title: "Set") package var setNumber: Int

    package init() {}
    package init(snapshot: WorkoutSnapshot) {
        workout = snapshot.sessionID?.uuidString ?? ""
        exercise = snapshot.liftID ?? ""
        setNumber = snapshot.setNumber ?? 0
    }

    package func perform() async throws -> some IntentResult {
        if let snapshot = WidgetBridge.snapshot(), snapshot.sessionID?.uuidString == workout,
           snapshot.liftID == exercise, snapshot.setNumber == setNumber, snapshot.reps != nil {
            WidgetBridge.enqueue(.init(action: .quickSet, snapshot: snapshot, weight: snapshot.weight))
        }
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
