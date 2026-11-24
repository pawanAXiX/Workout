// swift-tools-version: 6.0

import PackageDescription

// Keep the deployment target on iOS 17 while recording the SDK used by the Linux build.
let sdkFlags = Context.environment["MYWORKOUT_IOS_SDK_VERSION"].map {
    ["-Xlinker", "-platform_version", "-Xlinker", "ios", "-Xlinker", "17.0", "-Xlinker", $0]
} ?? []

let package = Package(
    name: "MyWorkout",
    platforms: [.iOS(.v17), .watchOS(.v10)],
    products: [
        .library(name: "MyWorkout", targets: ["MyWorkout"]),
        .library(name: "MyWorkoutWidgets", targets: ["MyWorkoutWidgets"])
    ],
    targets: [
        .target(name: "WorkoutCore"),
        .target(name: "WorkoutSystem"),
        .target(name: "MyWorkout", dependencies: ["WorkoutCore", "WorkoutSystem"],
                linkerSettings: [
                    .linkedLibrary("sqlite3", .when(platforms: [.iOS])),
                    .unsafeFlags(["-Xlinker", "-adhoc_codesign"] + sdkFlags, .when(platforms: [.iOS]))
                ]),
        .target(name: "MyWorkoutWidgets", dependencies: ["WorkoutSystem"]),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore"])
    ]
)
