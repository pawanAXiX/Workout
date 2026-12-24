# Plate Logic implementation status — updated 2026-12-23

Implemented against the four concept screens in `Mockups/PlateLogic` and the current (already modified) working tree. The concepts are reference images, not device screenshots. Verification on this Linux host is source-only plus cross-platform `WorkoutCore` tests; no iOS Simulator/device runtime was available.

## 2026-12-23 reconciliation and UI alignment

- Restored the actual **Plate Logic** palette in `WorkoutStyle.swift`: navy is the fixed hero (`#17213B`), chalk paper `#F4EFE7`, warm surface `#FFFDF9`, peach action `#FFB6A0` with navy ink, burnt-coral `accent` `#A94729` for text/links on light, soft peach `#FFE1D6`, success `#2D6B58`. Every adaptive token has separate light, dark and Increase Contrast values. `PrimaryButton` is now a peach capsule with navy text; the previous blue palette was removed.
- Added the shared `PlateProgressMark` barbell-plate progress motif and used it in the Today hero, logger set header and Progress strength hero.
- **Today** (`WorkoutHome.swift`): rebuilt the main state card as a navy hero with cycle/session overline, session name, exercise/set summary, exercise preview with target column, plate mark, and one primary action per state (`Start workout`, `Resume workout`, `View logged workout`, `Undo extra rest day`). Recovery/closed/paused/completed states preserved. Weekly strip, Up next and secondary options sit below; compact/AX stack in one column, regular width uses two columns.
- **Logger** (`WorkoutLogger.swift`): large title exercise cover, `Set N of M` header with plate mark, inline Last time / Suggested panel with `Use` pill, numeric entry card with circular 44pt steppers, soft-peach RIR/good-form strip, circular back control, peach rest-timer surface and anchored peach `Log set` action. Finish remains a toolbar action with a visible “Log one working set to finish.” prerequisite.
- **Progress** (`WorkoutInsights.swift`, `TrainingCharts.swift`): compact overview now leads with the lift-progress experience (exercise picker, navy estimated-1RM/top-load hero with plate mark, load-trend chart, recent-session rows), adds a profile avatar in the toolbar, and keeps the weekly summary and explore categories below. Lift trend uses a navy line over a peach area with coral points; other chart bars use navy/chalk for contrast in both themes.
- **Coach** (`CoachView.swift`): proposal cards now match the reviewable change pattern: `PROPOSED CHANGE` overline, prominent title, struck-through previous exercise row, soft-peach replacement row with coral bar and set/rep target, reason copy, navy filled `Review changes` and quiet `Not now` action. Existing applied/dismissed/failed states, issue repair flow, receipt disclosure and undo were preserved.
- Long-press/selection rows in Coach now use `WorkoutRowButtonStyle` for visible pressed feedback.
- Contrast validation: `python3 scripts/quality/source_hints.py` passes all 60 text token pairs (light/dark/increase-contrast combinations).

## Verified on this host (2026-12-23)

- `swiftc -parse` sweep over every modified/untracked Swift file: passes.
- `swift test --build-system native --scratch-path /tmp/gym-audit-1223`: **283 tests in 4 suites passed**.
- `python3 scripts/quality/source_hints.py --output /tmp/hints-plate.json`: contrast passed, 60 text pairs (339 source hints remain for internal review).

## Earlier remediation retained

- Repaired the duplicated Coach view body/modifiers that prevented Swift parsing. Retained preset actions, chat retry, draft handling and request review; completed the regular-width chat sidebar.
- Added contextual rest-notification and iCloud recovery alerts (`WorkoutRecoveryIssue` with Open Settings / Retry / Cancel), preserving local inline errors and the generic fallback.
- Retired custom fonts from the app target; system text styles and monospaced numeric fields are used. Reference fonts/images stay in untracked `Design/ReferenceAssets`, outside the app target.
- Profile and Settings retain the consolidated native Form navigation. Legacy `SheetHeader` usages were migrated to native titled navigation sheets; destructive confirmation flows preserved.
- Replaced the global thirty-second tab refresh with a foreground calendar-day task. Startup exposes a loading state, defers storage opening until the root task, and queues deep links during bootstrap. SQLite adapters remain main-actor isolated.
- Verified the interrupted schedule and preset work in the full domain suite. The logger uses placement-specific previous-hit history for “Last time” while keeping the tested canonical-exercise suggestion behavior.

## Feature slices present from prior work (runtime QA still required)

- Skippable first-run onboarding with equipment, days/week, experience and starter program review.
- Finish-workout receipt after saving, with recovery ratings using five choices plus a separate Skip affordance.
- Coach change receipts with before/after exercise specifications, scope and undo; validated proposal review remains.
- Program Health Map in Progress → Muscles using planned cycle coverage, rolling workload, frequency and check-ins.
- Gym mode / Live Set: keeps the logger awake, larger touch targets, Live Activity and Watch integration.
- Equipment-aware load inventory: optional kg increments/available loads, down-rounding in suggestions, plate math.
- Exercise import/export reliability, recovery alerts and settings consolidation covered by the test suite.

## Unverified / remaining work

- No Xcode/iOS SDK or Simulator on this host: SwiftUI code is parse-checked only, not type-checked or built for device here.
- Runtime QA still required on device/simulator: small iPhone, iPad regular width, largest Dynamic Type, VoiceOver, Bold Text, Reduce Motion, Increase Contrast, light/dark, Watch and Live Activities.
- The existing `dist/` IPA builds predate the latest UI changes; rebuild and re-sign on a macOS/Xcode environment before distribution.
- Some bespoke row `.buttonStyle(.plain)` uses remain for icon-only or already-styled controls; audit pressed-state coverage during device QA.

## Version 4.0 (build 67) follow-up (historical)

- Equipment profiles now optionally store kilogram increments and available loads. The logger explicitly rounds down to a listed load without changing the stored progression target; unknown inventory leaves existing behavior unchanged. Plate sizes assume matching pairs, and listed machine/cable stacks are location-wide rather than per-machine inventories.
- The normal logger finish flow retains its sheet after a successful save and shows a saved-workout receipt. History already offers the same recap.
- Applied Coach program proposals retain a Codable receipt with before/after exercise specifications, rationale, scope, date and deload interval; the existing revision-safe undo is retained and the receipt is marked undone.
- Progress → Muscles includes a program health map with planned cycle coverage, the current and previous seven-day workloads, training frequency, and self-reported energy/soreness check-ins.
- Gym mode keeps the visible logger awake and increases the logging action's touch area. Native system snapshots expose attainable loads and suppress quick suggestions when equipment is unavailable. Live Activities show proposed reps/load and a link to the logger; the Watch view requests iPhone review if no target is available.
- New, empty installations can skip setup or review and activate an equipment-filtered starter program. Existing/migrated installations do not see this prompt.
- Startup decoding, reconciliation, nutrition defaults, and archive encoding use a detached task over immutable data. SQLite opening, migration, reads and atomic commits remain on their original main actor to preserve adapter safety. No-op database writes are skipped.
- Source checks cover widget code and the app; physical device tests of iPad, extreme Dynamic Type, Watch, and Live Activities remain required. The Linux LiveContainer package is not an App Store-signed native distribution.

### Build verification (historical, build 67)

- dist/MyWorkout-4.0-build67.ipa: optimized ARM64 iOS 17+ executable, same production bundle ID, 4.0 (67); verified ZIP CRC, SQLite linkage, 4,518 hashed code pages, no debug QA markers, and included privacy manifest.
- SHA-256: 3e0b3fbbafda6d2584f03d402185b9a0cdf45c2179b763c6921cca712cf92680.
- 266 Swift tests and 20 Python tests passed; 60 token contrast pairs passed. App and widget iOS type-check passed at that time.
- The usual xtool planning process stalled on a CFSocket error. The release executable was built with the installed iOS 27.2 SDK, rebuilding WorkoutCore and MyWorkout from current sources and linking the existing unchanged WorkoutStorage and WorkoutSystem release objects, then packaged with a verified ad-hoc signature. Native Watch/Widget embedding and device runtime QA were not performed.
