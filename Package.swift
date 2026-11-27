// swift-tools-version: 6.0

import PackageDescription

// Keep the deployment target on iOS 17 while recording the SDK used by the Linux build.
let sdkFlags = Context.environment["MYWORKOUT_IOS_SDK_VERSION"].map {
    ["-Xlinker", "-platform_version", "-Xlinker", "ios", "-Xlinker", "17.0", "-Xlinker", $0]
} ?? []

// Explicit opt-in for the separately identified iPhone test app. Even with the
// environment set, Release never receives the test compilation condition.
let testSettings: [SwiftSetting] = Context.environment["MYWORKOUT_TEST_BUILD"] == "1"
    ? [.define("WORKOUT_TEST", .when(configuration: .debug))] : []

let package = Package(
    name: "MyWorkout",
    platforms: [.iOS(.v17), .watchOS(.v10)],
    products: [
        .library(name: "MyWorkout", targets: ["MyWorkout"]),
        .library(name: "MyWorkoutWidgets", targets: ["MyWorkoutWidgets"])
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "WorkoutStorage", dependencies: ["CSQLite"]),
        .target(name: "WorkoutCore", swiftSettings: testSettings),
        .target(name: "WorkoutSystem", swiftSettings: testSettings),
        .target(name: "MyWorkout", dependencies: ["WorkoutCore", "WorkoutSystem", "WorkoutStorage"],
                swiftSettings: testSettings,
                linkerSettings: [
                    .linkedLibrary("sqlite3", .when(platforms: [.iOS])),
                    .unsafeFlags(["-Xlinker", "-adhoc_codesign"] + sdkFlags, .when(platforms: [.iOS]))
                ]),
        .target(name: "MyWorkoutWidgets", dependencies: ["WorkoutSystem"]),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore", "WorkoutStorage", "CSQLite"])
    ]
)
