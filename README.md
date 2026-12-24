# My Workout

See the [My Workout Feature Guide](docs/App-Features.md) for the full feature list and the [product review](docs/Product-Review.md) for research, improvements and verification status.

Current LiveContainer release **4.1 (69)**. Today, workout logging, Progress, Coach, and Profile have a streamlined layout with larger controls, adaptive text, and updated light and dark colors. The ARM64 IPA passed archive and ad-hoc signature verification. Physical-device accessibility checks remain outstanding.

Build 52 adds Camera, Photos and Files food input, Manage Saved Data, custom nutrient editing/deletion with unit conversion, exact measurement editing, and historical workout/exercise/set corrections. App calculations update from the saved values; new Coach tools share the same validation. See [saved data editing and AI coverage](docs/Saved-Data-Editing.md).

Build 51 adds food-photo nutrition in Coach and Add Nutrition, a configurable nutrient catalog, related nutrient amount rows and schema-3 migration. Add Calcium (mg), for example, to include it in future estimates automatically. See the [photo nutrition flow and review](docs/Food-Photo-Nutrition.md) and [database audit](docs/Database-Audit-51.md), including device settings and cloud boundaries.

Build 50 connects the new features to Coach: equipment profile creation/editing/selection/deletion, equipment compatibility and alternatives, superset pairing/unpairing, exact seven-day workload comparisons and text recap sharing. “Open Program” and “Open Progress” match the visible tabs. Coach can open equipment/session/pairing/provider-management screens. Changes retain review, privacy and stale-target protections; system authorization and share destination choices remain user-controlled. See the [current AI action audit](docs/Coach-Action-Audit.md).

Version 3.3 adopts a PUSH-inspired neutral light/dark design with native tabs: **Today, Program, History, Progress, Coach**. Open Profile from Today for equipment locations, preferences, accounts, app settings and data/files. Today prioritizes the workout and session plan; secondary nutrition and measurement controls are expandable.

New: named equipment locations and filtered/ranked swaps, a session equipment review, supersets with alternating working sets and rest after each round, seven-day muscle workload compared with the previous period, and text summary sharing. Choose **Exercise tools → Configure Superset** before logging either movement; keep the pairing for future workouts if desired. Equipment selection never silently changes a program. Full JSON backups preserve locations and pairings. See the [PUSH comparison and design review](docs/PUSH-Comparison-and-Design.md) for feature coverage and remaining gaps.

## LiveContainer

Open `dist/MyWorkout-4.1-build69.ipa` in LiveContainer on iOS 17 or later. Choose **Replace** during an upgrade and keep the existing data container. The built-in plan updates for future workouts. Logged workouts, in-progress sessions, custom programs, and existing prescription edits keep their data.

Log weight, height, waist, or body fat from **Profile → Update measurements** or **Today → Log measurements**. Save or share a full backup from **Settings → Data & files**. Google account backup and automatic backup are implemented, with one-time [Google Cloud setup](docs/Google-Setup.md) required before sign-in is enabled. Enter the OAuth client ID and secret in **Profile → Accounts & sync → Google → Add Google credentials**; no rebuild is needed. You can also share a full backup file to Drive yourself. API keys, Google tokens and chat history are excluded from backups.

Build 47 adds a Profile section for measurements, training and nutrition preferences, and connected accounts. Exercise rep targets stay in the program exercise editor. See [Profile and scope](docs/Profile-and-Scope.md) for the navigation map and research. Build 46 supports switching programs without losing unfinished sessions, session-only exercise removal, deletion locks and automatic nutrition defaults for missed days. See [workspace behavior](docs/Program-Workspaces.md).

Version 3.1 adds saved four-week projections, changes for individual days, session extras, muscle captions, training charts, a glossary, CSV history import, nutrition tracking, AI providers and a Coach tab with reviewed program edits and undo. AI features need your own provider key in Settings. Device checks are left to the owner as requested; see [QA status](docs/QA_LOG.md).

Rebuild on Linux from the project directory.

```bash
APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_IOS_SDK_VERSION=27.2 xtool dev build --configuration release --ipa
```

Set `MYWORKOUT_IOS_SDK_VERSION` to your installed iOS SDK version. Use SDK 26 or later for the Liquid Glass interface. xtool writes `xtool/MyWorkout.ipa` with an ad-hoc executable signature. LiveContainer signs the app with its imported certificate. The Linux build uses local SQLite because the current xtool macro server cannot expand SwiftData’s `@Model` macro.

## Native Apple build

The XcodeGen specification in `project.yml` defines the SQLite-backed iPhone build, WidgetKit extension, and watchOS companion. A legacy SwiftData reader migrates older native stores into SQLite. On a Mac with Xcode and XcodeGen, run `xcodegen generate`, open `MyWorkout.xcodeproj`, and choose your signing team for the phone, Watch, and widget targets. Use a direct device install or an archive for distribution.

Configure the App Group `group.com.myworkout.traininglog` for both the iPhone app and the widget extension. Enable HealthKit on the iPhone app and associate it with the CloudKit container `iCloud.com.myworkout.traininglog`. The app syncs with the iCloud account signed into iOS. CloudKit uses a private record type named `WorkoutBackup` with an Asset field named `backup`. Deploy the schema to production in CloudKit Console before distributing outside a development profile. If you change identifiers, update the bundle IDs, app group, CloudKit container, and Watch companion identifier together.

Body measurements are included in full local exports. iCloud sync covers programs, cycle progress, and workout history.
The native build requires iOS 17 and watchOS 10 or later. Control Center controls require iOS 18. In LiveContainer the workout logger and local exports are available. Widgets, Live Activities, Control Center, HealthKit, iCloud, and Apple Watch are configured for the native installation. Test those features on provisioned physical devices before distributing the app.

## Tests

```bash
swift test
```

On Linux, if the SwiftBuild service cannot open its sockets, Swift 6.4 can run the same tests with `swift test --build-system native`.

## Production finishing and iPhone testing

`GOAL.md` is the current contract: a separate **My Workout Test** app, manual iPhone rounds and distinct built/owner-verified statuses. There is no Mac/simulator dependency. Run `scripts/check.sh` for the Swift/Python tests, both iOS builds, warnings, high-confidence secret scan, calculated token contrast and source hints. It preserves the production bundle ID and creates the test app only in an isolated source copy.

Start with [R0 test sheet](docs/quality/rounds/R0/TEST-SHEET.md) and [results](docs/quality/rounds/R0/RESULTS.md); exact IPA/hash are in [R0 artifact record](docs/quality/rounds/R0/ARTIFACT.json). Back up the real app and add My Workout Test separately in LiveContainer. Do not install the intermediate production-check IPA over your real app.

See [Test Lab and isolation](docs/quality/TEST-LAB.md), [progress](docs/quality/PROGRESS.md), [source audit](docs/quality/AUDIT.md), [backlog](docs/quality/BACKLOG.md), [comparison/licenses](docs/quality/COMPARISON.md) and [architecture](docs/ARCHITECTURE.md). Screens and device integrations remain unverified until the owner tests them. Local commits use finish/production; nothing is pushed or published.
