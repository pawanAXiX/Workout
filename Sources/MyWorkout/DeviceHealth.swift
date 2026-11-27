#if os(iOS)
import WorkoutCore
import HealthKit
import Foundation

enum NativeConfiguration {
    static var enabled: Bool {
        #if WORKOUT_TEST
        false
        #else
        Bundle.main.object(forInfoDictionaryKey: "WorkoutNativeServices") as? Bool == true
        #endif
    }
}

extension WorkoutStore {
    @discardableResult
    func setHealthEnabled(_ enabled: Bool) async -> Bool {
        if !enabled { return update { $0.healthEnabled = false } }
        guard NativeConfiguration.enabled, HKHealthStore.isHealthDataAvailable() else {
            error = "Apple Health requires the natively signed build with the HealthKit capability."
            return false
        }
        let store = HKHealthStore()
        do {
            let type = HKObjectType.workoutType()
            try await store.requestAuthorization(toShare: [type], read: [])
            guard store.authorizationStatus(for: type) == .sharingAuthorized else {
                error = "Workout sharing is off. Allow My Workout to write workouts in Apple Health."
                return false
            }
            return update { $0.healthEnabled = true }
        } catch { self.error = error.localizedDescription }
        return false
    }

    func syncHealthWorkout(_ entry: WorkoutEntry) async {
        guard NativeConfiguration.enabled, !log.healthSynced.contains(entry.id), let end = entry.completed else { return }
        let store = HKHealthStore()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: entry.started)
            try await builder.addMetadata([HKMetadataKeySyncIdentifier: entry.id.uuidString,
                                           HKMetadataKeySyncVersion: 1])
            try await builder.endCollection(at: max(entry.started.addingTimeInterval(1), end))
            guard try await builder.finishWorkout() != nil else { return }
            update { $0.healthSynced.insert(entry.id) }
        } catch { self.error = "Apple Health couldn’t save the workout. \(error.localizedDescription)" }
    }
}
#endif
