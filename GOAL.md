# GOAL: Finish My Workout to production quality

## Current owner instruction, 30 November 2026

The owner cannot provide test data and explicitly requested an autonomous final UI/feature/Coach review followed by a version 3.5 build. Do not wait for R0/R1 results or request further manual device evidence for this release. Keep RIR automatic with no manual input. Preserve the data and privacy rules below, run all available local checks, and state device/live-service verification limits honestly. This supersedes the manual-round exit gates for the requested 3.5 handoff; it does not mark those rounds passed.


Baseline: version 3.4.0 (build 51), bundle `com.myworkout.traininglog`.
This file is the contract for the goal. Re-read it at the start of every phase.

## 1. Mission

Turn My Workout from a feature-complete build into a polished, accessible, well-architected iOS strength-training app that a demanding user would trust and enjoy every day. Priorities, in order:

1. Never lose or corrupt user data.
2. Logging a set in the gym is fast, obvious and one-handed.
3. Every screen is accessible and visually finished.
4. The code is clean, layered, tested and maintainable.
5. Useful features that are missing get added without making the app more confusing.

When two priorities conflict, the lower number wins. Polishing what exists matters more than adding features.

## 2. Starting facts (verify each against source)

- SwiftUI, iOS 17 minimum, SQLite schema 3, no third-party dependencies.
- Built on Linux with Swift 6.4.2, SDK 27.2 and xtool (see `BUILD_NOTES.md`). 162 tests pass.
- **No screen has been verified visually.** `QA_LOG.md` lists device checks as not run. Compilation is not UI verification.
- **There is no Mac, iOS Simulator or UI automation.** The owner tests every build by hand on an iPhone through LiveContainer and is the only source of visual and device evidence. Do not plan around Xcode, XCUITest or macOS runners.
- The 3.4.0 package contains only the executable, `Info.plist` and one `AppIcon.png`: no privacy manifest, localization resources or asset catalog. No widget or Watch extension is packaged.
- It declares iPhone and iPad. iPhone is portrait only.
- Appear to be absent: onboarding, lb units, drop sets / AMRAP / myo-reps, editing logged sets in past workouts, delete-all-data. Cardio (time/distance) logging also needs checking.
- Coach registers 102 tools.
- `App-Features.md` contradicts itself (3.2 header, old Cycle/Insights names, old ivory/olive style, manual RIR described as both present and removed, old tool counts).

Read first: `AGENTS.md` if present, `README.md`, `BUILD_NOTES.md`, `QA_LOG.md`, `App-Features.md`, `Data-Architecture.md`, `Database-Audit-51.md`, `Coach-Action-Audit.md`, `PUSH-Comparison-and-Design.md`, `Food-Photo-Nutrition.md`, `.design-rules/SKILL.md` and its references, then `Sources/` and `Tests/`. Where documents disagree with code, the code is the truth; record the difference.

## 3. Hard rules

**Data and compatibility**
- Keep the bundle ID and iOS 17 minimum. Existing installs must upgrade in place.
- Every existing database version and backup fixture (v3.0 onward) must still load. Any schema change needs a transactional migration, a test from each earlier version, and an automatic database copy taken before migrating.
- Historical workouts stay as performed. Editing the past is only ever an explicit user action.
- Keep the Linux xtool release build and the ad-hoc signing option used for LiveContainer.

**Security and privacy**
- Keys and tokens stay in protected storage, never in source, logs, fixtures, screenshots, reports or exports.
- Keep per-provider consent, sharing controls and review-before-save for AI actions.
- No analytics, ads, tracking or new network destinations.
- Tests use stubs. Never call paid providers or real accounts.

**Licensing**
- GPL and AGPL projects are for studying behavior only. Do not copy or translate their code, assets, text or data.
- Reuse code only from permissively licensed sources, after reading the LICENSE yourself, and record it in `THIRD_PARTY_NOTICES.md`.
- Check media and datasets separately from code licences.
- Never copy PUSH branding, artwork, videos, wording or screen layouts one-for-one.

**Honesty**
- Mark a check as passed only if you ran it and read the result, or the owner reported it passed. Open every screenshot the owner provides and look at it.
- Keep two statuses for UI work: **built** (compiles, local checks pass) and **verified** (owner passed it on the iPhone). Never present built as verified.
- Never delete, skip or weaken a test to get green.

**Git**
- Work on branch `finish/production`. Commit small, working steps.
- Do not push, publish a release or submit to any store unless the owner asks.

## 4. Manual test rounds

The owner tests in rounds. Make each round cheap to run and impossible to misread.

For round `Rn`, create `docs/quality/rounds/Rn/` containing:
- `TEST-SHEET.md`: what changed, install and backup steps, then numbered checks (`Rn-01`). Each has the screen to open, the settings to use, short steps, the expected result and the screenshot filename if one is needed. Plain language, most important first.
- `RESULTS.md`: a prefilled list where the owner writes PASS, FAIL or SKIP and a note.
- `screenshots/`: where the owner puts images.

Limits: one round takes the owner about 30–45 minutes and has at most 30 checks. Ask only for evidence you will use. Retest only failures and areas affected by fixes.

Every handover gives the IPA path, its SHA-256, the test sheet path and the estimated time.

When a round is ready, continue only work that does not depend on its outcome, and stay at most one round ahead. When nothing independent remains, end your turn with `WAITING FOR TEST ROUND Rn`. Do not invent work, assume results or mark the goal complete while waiting.

When results arrive, record them in `QA_LOG.md`, reproduce each failure with a test where possible, fix it and list it for retest. A skipped check stays unverified.

Planned rounds: R0 baseline, R1 upgrade and regression, R2 design and navigation, R3a–c screen finish, R4 features (in batches), R5 release candidate.

## 5. Phases

Meet each phase's exit condition before starting work that depends on it. Section 4 says what may continue while waiting for the owner.

### Phase 0: Build the testing loop

- Run the existing tests and release build. Record the baseline.
- Produce a separate test build named "My Workout Test" with bundle ID `com.myworkout.traininglog.test` and its own data, so testing cannot touch real records. The release build keeps the original ID.
- In the test build only, add a **Test Lab** screen that:
  - loads sample data: fresh install, typical user, active workout, three years of history, very long names, failing network;
  - opens any screen or state directly, including empty, loading and error states;
  - previews text sizes, light and dark, long translated text and right-to-left;
  - shows timings for launch, saving a set, History, charts and export;
  - copies a report with build, device model, iOS version, display settings, current screen and recent errors, with no personal data.
- Confirm that Test Lab and sample data are compiled out of release builds.
- Add `scripts/check.sh`: tests, test and release builds, warnings, secret scan, color contrast calculated from design tokens, and source checks for fixed font sizes, unlabeled icon buttons, undersized targets and hard-coded text. Treat source checks as hints, not proof.
- Move screen state and logic into platform-free types that can be tested on Linux.
- Hand over R0: screenshots of the main screens as they are now, a smoke test, the device model and iOS version, and whether an iPad is available.

Exit: `scripts/check.sh` passes, the owner has installed the test build, and R0 screenshots are reviewed. Phase 1 source review and comparison may proceed while waiting.

### Phase 1: Audit and compare

Write `docs/quality/AUDIT.md`: for every screen and flow, list defects in hierarchy, layout, copy, navigation, states, accessibility, performance and code, each with evidence, severity (P0 data loss/crash/blocker, P1 major, P2 polish) and a fix.

Cover at least: onboarding, Today, logger, rest timer, finish and summary, Program, program editor and management, add/swap exercise, supersets, equipment, History, Progress and charts, Nutrition, food photo, body metrics, Coach and action cards, consent, video guides, plate calculator, glossary, Profile, Settings, providers, backup/restore, import/export.

Write `docs/quality/COMPARISON.md` after studying these. Inspect real source, screenshots and docs, and re-check each licence.

| Reference | Licence seen | Study it for |
|---|---|---|
| github.com/ischys-app/Ischys | MIT | Fast logging, set types, local-first, Watch and Live Activity |
| github.com/kabouzeid/Iron (old, SwiftUI) | GPL-3.0 | Native iOS patterns |
| github.com/LiamMorrow/LiftLog | AGPL-3.0 | Simple logging flow |
| github.com/astashov/liftosaur | AGPL-3.0 | Progression rules, muscle map, plates |
| github.com/DuarteSantos8/openGym | AGPL-3.0, media separate | Muscle recovery views, imports |
| github.com/wger-project/wger | AGPL-3.0 | Web system: data model, API, exercise catalog |
| github.com/yuhonas/free-exercise-db | Unlicense | Exercise data; verify image provenance before use |
| PUSH: apps.apple.com/us/app/id1621689462 | Proprietary | Public listing and release notes only |

Search GitHub for stronger or newer projects too. For each capability record: who has it, what we do now, the user value, cost, risk, and Adopt / Improve / Skip with a reason. Do not add a feature just because another app has it.

Exit: a ranked backlog in `docs/quality/BACKLOG.md`, each item with testable acceptance criteria.

### Phase 2: Architecture

Add characterization tests before refactoring. Change structure in small steps with no behavior change.

- Layers: `WorkoutCore` (pure domain, no UI or platform imports), storage, system integrations, UI. Dependencies point inward, with protocols at the boundaries and injected clocks, network and storage.
- One validated command path for every mutation, shared by manual UI and Coach.
- Split oversized types and files by feature. Treat about 400 lines per file as a prompt to review, not a quota.
- Strict Swift concurrency with no warnings. UI state on the main actor; database, image and network work off it.
- Typed errors that reach the user as plain language with a recovery action. No force unwraps or silent `try?` where a failure matters.
- Privacy-safe `Logger` categories.
- Measure with the three-year sample data: launch, saving one set, History, chart loading, export. If saving revalidates or rewrites the whole log, make it incremental. Set budgets in `docs/ARCHITECTURE.md`; test domain and storage on Linux and take device timings from Test Lab.
- Corrupt or unreadable database: keep the file, explain, and offer export or restore. Never silently start empty.
- Keep the hybrid relational/JSON design unless a concrete defect justifies changing it.
- Write short decision records for significant choices.

Exit: all tests pass, upgrade tests pass, `docs/ARCHITECTURE.md` matches the code, and the owner passes R1.

### Phase 3: Design system and navigation

- Write `docs/DESIGN.md`: color roles, type styles, spacing, shape, icons, motion, haptics, voice and tone. Implement as tokens and shared components (buttons, cards, set row, number entry, empty/loading/error states, confirmation, undo banner). Screens stop styling themselves.
- Keep a restrained, training-focused look with system fonts and controls. Add proper app icon variants and an accent color.
- Map every screen and action before moving anything. Keep the five tabs unless the audit shows a better structure.
- Navigation rules:
  - Drill-down uses push. A sheet is for a short, self-contained task. Never stack sheets.
  - Alerts only for decisions that need one now. Destructive actions get a specific confirmation or Undo.
  - Menus are grouped; destructive items last. No primary action hidden only in a menu, swipe or long press.
  - Advanced options are progressively disclosed. Each setting lives in exactly one place. Settings is searchable.
  - One primary action per screen. The same thing has the same name everywhere.
- Gym-floor targets: start or resume today's workout in one tap from launch; repeat the suggested set in one tap; fix a mistake without leaving the logger; logger state survives interruption and relaunch.
- Support iPhone landscape. Build a dedicated iPad layout only if the owner can test one; otherwise keep iPad usable and report it as unverified.
- Asset catalogs and String Catalogs may not compile under the Linux build. Confirm they reach the IPA; if not, use a format that does.

Exit: shared components are in use, the navigation map matches the app, and the owner passes R2.

### Phase 4: Screen-by-screen finish and accessibility

Work in this order: Today and logger; Program, History and Progress; Nutrition, Coach, Profile and Settings. Fix each screen, run local checks, then hand over its round. A screen is done only when all of this holds and the owner has verified what can be tested on the device.

- Empty, loading, partial, error, offline, success and long-content states are designed.
- No clipping, overlap, unusable truncation or horizontal overflow on the owner's iPhone, in light and dark, including the largest accessibility text size.
- Targets at least 44×44 pt. Text contrast at least 4.5:1 (3:1 for large text and meaningful non-text elements) in light, dark and increased contrast.
- VoiceOver: correct labels, values, traits, headings and order; focus moves sensibly after sheets, deletes and saves; rest timer and save results are announced; every gesture has a custom action.
- Voice Control: every control can be spoken, and spoken names match visible labels.
- Switch Control and Full Keyboard Access paths exist.
- Meaning never depends on color, sound, haptics or motion alone. Reduce Motion, Reduce Transparency and Bold Text are respected.
- Charts have audio-graph descriptors and a text or table alternative.
- Keyboard: correct type, Next/Done, nothing hidden behind it, input kept after errors.
- Dates, numbers and units are locale-aware. User-facing text is localizable; preview long text and right-to-left in Test Lab.
- Test sheets give exact steps for VoiceOver, Voice Control, text size, contrast and motion settings, including how to turn each on and off. Switch Control and keyboard checks may be marked optional.

Check against Apple's Accessibility Nutrition Label criteria (VoiceOver, Voice Control, Larger Text, Dark Interface, Differentiate Without Color, Sufficient Contrast, Reduced Motion). Claim support only after the owner's device checks.

Exit: the owner passes R3a–c.

### Phase 5: Features

Confirm each gap in source, then build in this order. Each needs domain tests, owner checks, accessibility, migration and backup/export support. Hand over in small batches.

1. Short, skippable onboarding: units, goal, schedule, equipment, starter program or import. Everything editable later.
2. kg/lb (and cm/in) with canonical stored values and no rounding drift; plates and increments follow the unit.
3. Edit and delete past workouts and sets, with Undo and recalculated records.
4. Set types: warm-up, working, drop, failure, AMRAP, myo-reps, each with correct effect on volume, records and progression. Time and distance logging.
5. Exercise library care: "Did you mean", merge duplicates keeping history, delete one exercise's history with confirmation.
6. Personal-record moment and richer workout summary, plus a shareable image card with a text alternative.
7. Import from Strong, Hevy and Fitbod exports with preview, mapping and all-or-nothing apply. Build only against real sample files; ask the owner if none exist.
8. Original or properly licensed muscle map with a labeled list equivalent.
9. Delete all data, with an export offered first.
10. Other Adopt items from the backlog that fit the priorities.

New features do not require new Coach tools. Keep all existing tools working and list new parity gaps in `Coach-Action-Audit.md`.

Out of scope: accounts, servers, social feeds, strength rankings against other users, subscriptions, Strava, and anything needing new paid services or Apple entitlements. List good ideas in the backlog.

### Phase 6: Release readiness

- Add the privacy manifest and any required usage descriptions; check required-reason API use.
- Stress interruption, low storage, offline, time zone and day rollover, large imports, repeated taps and upgrade from 51.
- Review the full diff as a hostile reviewer, using a separate subagent if available. Fix findings.
- Rewrite `App-Features.md`, update `README.md`, `AGENTS.md`, `QA_LOG.md` and release notes.
- Produce the IPA, hash and artifact record, with a new version and build number.
- Hand over R5: restore a build 51 backup of real data into the test build, check that everything carried over, and run the main daily flows. The owner replaces the real app only after R5 passes and a fresh full backup is saved.

## 6. Working loop

After each unit of work: run affected tests; run `scripts/check.sh` before every handover; commit; update `docs/quality/PROGRESS.md` (done, evidence, next, blocked). After context loss, resume from that file.

Decide reversible matters yourself and log them. Stop and ask only for: possible data loss, a licence question, a new dependency or paid service, removing a feature, a major navigation change that drops a tab, or a test round you need. While blocked, continue independent work that needs no answer.

## 7. Definition of done

- [ ] `scripts/check.sh` passes: all tests, both builds, no new warnings.
- [ ] Upgrade and restore tests pass from every schema version and fixture.
- [ ] Every screen passes the Phase 4 checks and is verified by the owner on the latest build that changed it.
- [ ] R5 passes. Untested devices, settings and live services are listed as unverified.
- [ ] No open P0 or P1. Remaining P2 items are listed with reasons.
- [ ] Performance budgets are met with the large sample data, including device timings.
- [ ] `ARCHITECTURE.md`, `DESIGN.md`, comparison, audit, backlog, notices and test results are current.
- [ ] Phase 5 items 1–9 are complete, or marked blocked with the reason.
- [ ] Final report: what changed, evidence for each box, before/after screenshots, what was not verified, and next steps.

Do not report the goal complete while any box lacks evidence. Say "blocked" or "partly complete" and name what is left.
