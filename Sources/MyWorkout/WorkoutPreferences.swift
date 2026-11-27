#if os(iOS)
import Foundation

/// Separate even if a hosting container shares its default preferences domain.
@MainActor
enum WorkoutPreferences {
    static let shared: UserDefaults = {
        #if WORKOUT_TEST
        guard let defaults = UserDefaults(suiteName: "com.myworkout.traininglog.test.preferences") else {
            preconditionFailure("Isolated test preferences are unavailable")
        }
        return defaults
        #else
        return UserDefaults.standard
        #endif
    }()

    static var secretService: String {
        #if WORKOUT_TEST
        "com.myworkout.traininglog.test.secrets"
        #else
        "com.myworkout.secrets"
        #endif
    }
    static var dataFolder: String {
        #if WORKOUT_TEST
        "My Workout Test"
        #else
        "My Workout"
        #endif
    }
    static var credentialFolder: String {
        #if WORKOUT_TEST
        "Protected Test Credentials"
        #else
        "Protected Credentials"
        #endif
    }
}
#endif
