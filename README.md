# My Workout

See the [My Workout 3.1 Feature Guide](docs/App-Features.md) for the full feature list.

## LiveContainer

Open `dist/MyWorkout-3.1.ipa` in LiveContainer on iOS 17 or later. Choose **Replace** during an upgrade and keep the existing data container. The built-in plan updates for future workouts. Logged workouts, in-progress sessions, custom programs, and existing prescription edits keep their data.

Log weight, waist, or body fat from **Today → Body metrics** or **Insights → Body metrics → Add**. Save or share a full backup from **Settings → Backups and exports**. Google account backup and automatic backup are implemented, with one-time [Google Cloud setup](docs/Google-Setup.md) required before sign-in is enabled. Enter the OAuth client ID and secret in **Settings → Google → Add Google credentials**; no rebuild is needed. You can also share a full backup file to Drive yourself. API keys, Google tokens and chat history are excluded from backups.

Version 3.1 adds saved four-week projections, changes for individual days, session extras, muscle captions, training charts, a glossary, CSV history import, nutrition tracking, AI providers and a Coach tab with reviewed program edits and undo. AI features need your own provider key in Settings. Device checks are left to the owner as requested; see [QA status](docs/QA_LOG.md).

Rebuild on Linux from the project directory.

```bash
APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_IOS_SDK_VERSION=27.2 xtool dev build --configuration release --ipa
```

Set `MYWORKOUT_IOS_SDK_VERSION` to your installed iOS SDK version. Use SDK 26 or later for the Liquid Glass interface. xtool writes `xtool/MyWorkout.ipa` with an ad-hoc executable signature. LiveContainer signs the app with its imported certificate. The Linux build uses local SQLite because the current xtool macro server cannot expand SwiftData’s `@Model` macro.

## Native Apple build

The XcodeGen specification in `project.yml` defines the SwiftData iPhone build, WidgetKit extension, and watchOS companion. On a Mac with Xcode and XcodeGen, run `xcodegen generate`, open `MyWorkout.xcodeproj`, and choose your signing team for the phone, Watch, and widget targets. Use a direct device install or an archive for distribution.

Configure the App Group `group.com.myworkout.traininglog` for both the iPhone app and the widget extension. Enable HealthKit on the iPhone app and associate it with the CloudKit container `iCloud.com.myworkout.traininglog`. The app syncs with the iCloud account signed into iOS. CloudKit uses a private record type named `WorkoutBackup` with an Asset field named `backup`. Deploy the schema to production in CloudKit Console before distributing outside a development profile. If you change identifiers, update the bundle IDs, app group, CloudKit container, and Watch companion identifier together.

Body measurements are included in full local exports. iCloud sync covers programs, cycle progress, and workout history.
The native build requires iOS 17 and watchOS 10 or later. Control Center controls require iOS 18. In LiveContainer the workout logger and local exports are available. Widgets, Live Activities, Control Center, HealthKit, iCloud, and Apple Watch are configured for the native installation. Test those features on provisioned physical devices before distributing the app.

## Tests

```bash
swift test
```

On Linux, if the SwiftBuild service cannot open its sockets, Swift 6.4 can run the same tests with `swift test --build-system native`.
