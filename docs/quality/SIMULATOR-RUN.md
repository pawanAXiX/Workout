> Historical, unused preparation. The current GOAL.md explicitly uses owner-operated iPhone rounds and does not plan around macOS or simulators. See TEST-LAB.md and rounds/R0 instead. No simulator execution is required or claimed by the active workflow.

# Local simulator capture and accessibility run

Status: **prepared; not run on macOS**. The owner requested skipping Git and confirmed no Mac is available. This setup does not pass Phase 0's original visual gate. The owner later authorized continuing at code level without visual testing; see decision 001.

## Requirements

A Mac with Xcode and a compatible iOS Simulator SDK (the app uses SDK-27-era APIs), preinstalled XcodeGen as already used by the native project, and Python 3. No Apple account, signing identity, Git remote, paid provider key or real customer database is needed. The script installs no tools and downloads no dependencies.

The native `project.yml`, deployment minimum, production bundle ID, xtool configuration and ad-hoc signing flag stay unchanged. The runner generates a separate project under `.build/quality-simulator`, with a Debug-only app named My Workout QA and bundle `com.myworkout.traininglog.quality`. The app refuses fixture mode outside that separate simulator bundle. The compiler removes every fixture/launch-hook declaration from Release builds. QA uses in-memory SQLite, synthetic data and offline HTTP stubs; it never opens the production database.

## Commands

From the repository root, inspect or prepare without Xcode (also works on Linux):

```sh
python3 scripts/quality/run_simulator.py
python3 scripts/quality/run_simulator.py --full
python3 scripts/quality/run_simulator.py --cases foodPhoto,editWorkoutLog
python3 -m unittest discover -s Tests/QualityToolTests -v
```

These generate a plan/spec. They do **not** execute a simulator or prove any UI property.

On a Mac, discover exact installed identifiers:

```sh
python3 scripts/quality/run_simulator.py --list-devices
```

Choose a compatible installed iOS runtime and the smallest supported iPhone, largest supported iPhone and one iPad device type. Do not supply a personal simulator UUID: the runner creates its own isolated devices.

For a smoke run, substitute the installed runtime/type identifiers:

```sh
python3 scripts/quality/run_simulator.py --run \
  --runtime RUNTIME_IDENTIFIER \
  --small-device-type SMALL_IPHONE_TYPE_IDENTIFIER
```

For an affected-screen iteration, add `--cases foodPhoto,editWorkoutLog` (or exact case IDs from the generated inventory).

At a phase exit, use the complete matrix:

```sh
python3 scripts/quality/run_simulator.py --run --full \
  --runtime RUNTIME_IDENTIFIER \
  --small-device-type SMALL_IPHONE_TYPE_IDENTIFIER \
  --large-device-type LARGE_IPHONE_TYPE_IDENTIFIER \
  --ipad-device-type IPAD_TYPE_IDENTIFIER
```

The full plan currently has 108 cases × 48 profiles = 5,184 launches. It is intentionally expensive; use smoke/affected runs during iterations and reserve full runs for phase exits. Xcode builds once for testing, then runs test-without-building for each profile. Only the first profile reruns the unit suite. Each profile independently captures UI failures, so an audit failure does not suppress the remaining screenshots. A build/setup failure is recorded as blocked/failed.

## Fixture and capture scope

- Fresh: the real built-in starter plan, no training/nutrition/body/chat records.
- Typical: synthetic training, nutrition, body data and pending Coach examples.
- Active workout: an unfinished session with one logged set; rest and finish flows are reachable.
- Three years: 548 synthetic completed sessions, 1,095 nutrition entries and weekly measurements.
- Long names: long program/workout/exercise/meal/chat content.
- Failing network: a seeded offline state plus an HTTP client that always fails without contacting a provider.

Registered Coach destinations are discovered from source rather than a frozen list. Additional journeys target the logger/rest timer, summary, consent, action confirmation, provider creation, library/nutrient/equipment forms and historical exercise/set forms. All routes and fixtures still need a Mac run to validate that the intended view actually appears. Account/native prerequisite failures are expected to be reported, not suppressed or counted as successful screen coverage. The generated inventory is a test plan, not evidence that every helper/private/system sheet has been exercised; Phase 0 cannot exit until actual screenshots and the screen/sheet inventory have been reconciled.

Each case captures and audits up to four scroll viewports. The accessibility audit uses `performAccessibilityAudit()` with no issue filters/suppressions. Every screenshot and accessibility tree is kept as an XCTest attachment. Four viewports are not a claim that every row of a three-year history was inspected; Phase 4 must verify representative long content and navigation in depth.

## Accessibility matrix honesty

Appearance and Dynamic Type are applied through supported SwiftUI configuration in the isolated app. Contrast uses the simulator's `increase_contrast` command; Reduce Transparency uses the simulator accessibility preference. These simulator interfaces vary across Xcode versions. The QA app checks the **actual UIKit** contrast/transparency values at launch and refuses a mismatched profile. Thus an unsupported or ineffective setting cannot silently become a passing screenshot. Any unavailable setting goes in results/owner checks until it can be applied and verified on the Mac.

The runner creates three fresh simulator devices, changes only those devices, and deletes only UUIDs it created. It never erases an existing simulator. The QA app's network protocol/client block HTTP traffic, and tests never enter real credentials or approve a paid request.

## Evidence and review

Results live under `docs/quality/evidence/simulator/<UTC timestamp>/`:

- `plan.json`: requested profiles/cases and explicit unexecuted/unreviewed flags.
- `runner.log`: command/build/test output, without dumping environment credentials.
- Per-profile `.xcresult` bundles, including test/audit failures.
- Exported screenshot/accessibility-tree attachments.
- `results.json`: exact runtime/device types, exit codes, setup blockers, attachment export status.

An exit code of zero means tests and attachment export ran successfully. It **does not** mean screenshots were reviewed or the production goal passed. `phase0Passed` and `screenshotsReviewed` remain false until the artifacts are inspected by the reviewer and the coverage/audit lists are reconciled. Open actual PNGs; verify expected screens, clipping, hierarchy, controls, all matrix settings and every audit finding. Record file paths and findings in PROGRESS.md before Phase 1.

Return the evidence directory (screenshots, logs, results.json and result bundles) for inspection here. Do not include personal app containers, databases or credentials.

References used for tooling/API setup: [XcodeGen project specification](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md), [Apple automated accessibility audits](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app), [Apple simulator environment testing](https://developer.apple.com/documentation/xcode/configuring-a-simulator-for-your-environment). No third-party implementation or protected reference assets were copied.

A baseline audit may fail because it discovers existing accessibility defects. Preserve those failures and screenshots for the Phase 1 backlog; do not suppress them merely to make Phase 0 green. Phase 0's visual exit requires complete, manually confirmed screen coverage and an explained list of baseline audit failures. Phase 4 later requires zero unexplained accessibility failures.
