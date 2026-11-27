# QA log

Baseline 3.0 tests passed on Linux, 12 tests. Baseline iOS release build passed.

P0 fixture restoration and P1 projection tests run through Swift Testing on Linux. Native SwiftData repository reopen and iPhone UI checks require an Apple runtime.

G-1 Projection persistence — NOT RUN (needs device).
G-2 Change workout — NOT RUN (needs device).
G-3 Extras — NOT RUN (needs device).
G-4 Muscle captions — NOT RUN (needs device).
G-5 Insights — NOT RUN (needs device).
G-6 Glossary — NOT RUN (needs device).
G-7 File formats — NOT RUN (needs device).
G-8 Calories — NOT RUN (needs device).
G-9 Google — NOT RUN (needs device).
G-10 AI providers — NOT RUN (needs device).
G-11 Chat — NOT RUN (needs device).
G-12 Apply — NOT RUN (needs device).
G-13 Regression — NOT RUN (needs device).

## Owner-deferred checks for 3.1

The owner explicitly requested implementation of all phases without running further checks and will perform their own checks after completion. No manual or live-account result is claimed. Release compilation is used to produce the IPA. Optional browser OAuth and streaming replies are not enabled; the primary device-code and complete-response flows are implemented.

**G-1 Projection persistence:** open Next four weeks → set start date 7 days ahead → choose "From step 1" → force-quit → reopen → both still set; list starts at step 1 on that date. Reset to today works. — **NOT RUN (needs device)**

**G-2 Change workout:** (a) Today → Change workout → pick Legs A → Today shows Legs A and "Changed from …". (b) Complete it → next workout is the successor of Legs A. (c) With an unfinished session the picker is disabled with the message. (d) Plan day +3 as Pull B → list re-flows; clear restores; closure day not changeable. — **NOT RUN (needs device)**

**G-3 Extras:** Pull day → Add exercise → search "hyper" → Hyperextension → log 2 sets → finish → History shows it tagged Extra → Insights volume includes it. Create a custom exercise with no muscles → cannot save. "Also add to program" on → appears in the next Pull day. — **NOT RUN (needs device)**

**G-4 Muscle captions:** visible in logger, Cycle, History, Add-exercise, Swap; "Set muscles" works on an exercise without data. — **NOT RUN (needs device)**

**G-5 Insights:** empty database shows empty states only; after logging two sessions of the same lift the Lift progress chart draws two points; deload bars distinguishable without color; Reduce Motion on → no animation; VoiceOver reads chart summaries. — **NOT RUN (needs device)**

**G-6 Glossary:** search "RIR"; info button on Set options opens the entry. — **NOT RUN (needs device)**

**G-7 File formats:** each tab shows an example; Copy and Share work; importing the shared History CSV example into a fresh install adds the sets; a broken CSV changes nothing. — **NOT RUN (needs device)**

**G-8 Calories:** add "Calories only" 500; add breakdown 30/50/10 → shows 410; edit, delete; set a target; past-day entry; Insights chart shows data. — **NOT RUN (needs device)**

**G-9 Google:** sign in via code; back up; sign out; sign in again; restore; turn on auto backup and finish a workout → "Last backup" time updates; airplane mode → readable error; revoke access in the Google account page → next backup shows sign-in-expired text. — **NOT RUN (needs device)**

**G-10 AI providers:** add Gemini, Claude, OpenAI with keys; fetch models shows a non-empty list; invalid key shows "The key was rejected."; manual model ID works; only one provider can be active; switching in chat changes the provider. — **NOT RUN (needs device)**

**G-11 Chat:** consent sheet appears once per provider; message sends and replies; Stop works; Retry after airplane mode; markdown renders; keyboard behaves; 30 messages scroll smoothly; relaunch keeps the conversation. — **NOT RUN (needs device)**

**G-12 Apply:** ask "Add hyperextensions to Pull A" → card appears → Review & apply → Pull A contains it in Cycle → Undo restores. With an active workout the Apply button explains why it is blocked. Prose-only advice shows "Make this applyable" and works. — **NOT RUN (needs device)**

**G-13 Regression:** restore the v3.0 backup; log a workout normally; finish early; deload; extra rest day; body metrics; exports; Google/AI settings absent of keys in exported files. — **NOT RUN (needs device)**

## Coach and guide checks for builds 37–41

The Linux suite validates the Gemini 2.5 Flash-Lite structured request with a stubbed provider response, complete program creation and persistence during an active workout, guide search routing, source fallback after a quota failure, and saving one guide for more than one matching exercise. The shared guide validator skipped an unavailable candidate and returned two valid Landmine Press tutorials in a live check. The app’s built-in guide lookup also validated 34 of 34 exercises through YouTube metadata with no API keys or AI request. Build 39 also found and verified live Dailymotion results for Zottman Curl and Kettlebell Windmill outside the library. The Swift suite checked that edits made during review are saved as a separate program. Build 40 checked key-free search confidence against a live public video index. Exact found no half-kneeling landmine press match while Broad found three related guides. The Swift suite also verified that collapsing a reply preserves the pending actions and receipts. Build 41 verified guide retry state across two processes. After checking Barbell Squat and persisting the remaining names, the restarted process requested only Cable Crunch and Face Pulls against live YouTube metadata.

- **Complete plan on device.** Ask Coach for a complete three-workout program with a rest step. Open **Review program**, check the exercise prescriptions and step order, then save. Confirm the new program appears in the program picker and the current training session remains selected. — **Not run on iPhone**
- **Contextual actions on device.** Ask for a general explanation of RIR, then request a specific program change or meal entry. Check that the explanation has no save panel and the requested change has a labeled action. Send another message and confirm the earlier action can still be opened. — **Not run on iPhone**
- **Guide discovery with a real account.** Ask for guides for two saved lifts with the configured provider. Inspect the source URLs and play a result. Assign one guide, use **Update all matched guides**, and open both exercises to confirm the saved assignments. — **Not run on iPhone**
- **Batch retry on device.** Start a full-library search, stop after at least one exercise completes, then choose **Retry remaining exercises**. Check that prior successful results remain available and the retry starts with unfinished exercises. — **Not run on iPhone**

## Relational storage checks for build 44

The Linux Swift suite passes 104 tests. New tests exercise the actual SQLite implementation with file-backed reopen, legacy record migration including unchanged measurements and program state, the real v3.0 backup fixture, foreign-key rejection, current and former slug uniqueness, transactional rollback, full restore and dependent set/chat cleanup. Catalog-only edits hydrate updated plan names and muscles without rewriting program rows while preserving workout snapshots. Core checks cover shared IDs across copied programs, stable set keys, shared renames, swaps, active snapshots across subsequent saves, chart continuity, duplicate custom exercise rejection, full backup round trips and Coach selection and guide assignment by canonical UUID.

The standard xtool iOS release compiles the relational storage, exercise pickers and Coach routing. SQLite is imported through a local system module without a host pkg-config library path, so cross-compilation links the SDK library.

- Upgrade an existing LiveContainer guest with real training data, check its history, active session, body measurements, saved guides and chats, then relaunch. Confirm copied programs share exercise names while retaining separate prescriptions. — **Not run on iPhone**
- On a native installation, verify the one-time SwiftData-to-SQLite conversion retains the old store and all user records. — **Not run on iPhone**
- Rename an exercise, complete another session, inspect its prior progress, and assign a guide from Coach using its exercise ID. — **Not run on iPhone**

## Product review and feature pass for build 45

114 Swift tests pass. New coverage verifies the complete 41-entry v3 PDF prescription fixture, exact/minimum plate combinations, closest-lower loading, invalid/fractional plate inputs, note mutations and limits, automatic timer behavior, training-preference privacy, tool schemas and credential exclusion, session recap calculations, stale-session rejection and SQLite round trips of the new fields. Existing migration, history, nutrition, measurements, progression, guide and provider-exchange tests remain passing.

The standard xtool release compiles the updated iOS UI and package. Twelve solid palette pairs were calculated using the WCAG luminance formula; all exceed 4.5:1, with the lowest at 5.92:1. This checks selected color pairs only. It does not replace rendered-material or assistive-technology testing.

The detailed request inventory, research sources, changes and iPhone acceptance checklist are in [Product review](Product-Review.md). VoiceOver, Switch Control, Voice Control, keyboard navigation, largest Dynamic Type, dark appearance, increased contrast, reduced transparency/motion, actual Gemini requests, real Google backup and LiveContainer installation remain **NOT RUN on iPhone**. No iOS Simulator or connected iPhone runtime is available in this Linux environment.

## Build 46 program workspaces and nutrition defaults

127 Swift tests pass. New cases verify switching and resuming two running sessions, stable IDs/sets/notes/timers, override remapping, session-only removal, empty sessions, active/locked deletion rejection, tombstoned history, discarded paused drafts, Coach schemas and controls, daily fallback catch-up and idempotence, partial-day handling, actual-data replacement, deleted fallback behavior, future-only configuration changes, moving-average provenance, SQLite reopen and v1-to-v2 migration.

The standard iOS release builds successfully. The finishing pass checked the affected controls in source and compilation. iPhone checks remain required for live switching with unsubmitted fields, session-removal confirmations, program locking/deletion, default filling across day rollover, keyboard/VoiceOver focus and actual LiveContainer upgrade behavior. See [Program workspaces](Program-Workspaces.md).


## Build 47: Profile, ownership and navigation

- **Passed locally:** 130 domain/storage tests; height save/read/delete, canonical history, privacy and JSON/SQLite reopening; targets independent by program/workout; release compilation and IPA verification. Logs: `BUILD_47.log`, `TEST_47.log`.
- **Not run on iPhone:** Profile navigation from Today and Settings; dated latest readings and same-day edits; trends; largest text sizes/VoiceOver; program menus and editor scope labels; Google connection/restore and provisioned Apple capabilities from Accounts & sync.
- **Scope:** Profile reuses existing metrics, preferences and account controllers. No new account system, profile table or redundant rep settings screen. See [decisions and research](Profile-and-Scope.md).


## Version 3.2.0 (48): AI action audit and Android handoff

- **Passed:** 138 Swift tests; 95 unique strict schemas with credential-argument rejection; whitelisted/permission-filtered state and pagination; origin-scoped retries and conversion selection; planned UUID insertion/default lookup; exact metric deletion; provider rename; existing domain/storage regressions.
- **Passed:** final iOS release, ZIP CRC, version/architecture/SDK SQLite and all 3,051 executable code-page hashes. Logs: `BUILD_48.log`, `TEST_48.log`.
- **Not run on iPhone:** real-model selection/execution for all tools, live advice conversion, exact retry with live sources, Google/native Apple flows, OS pickers, rendered accessibility and LiveContainer installation. Source coverage is not an end-to-end certification.
- **Delivered:** [95-tool audit](Coach-Action-Audit.md) and [Android developer changes handoff](Android-Developer-Changes-Handoff.md), covering the original build-34 report through this release with a separate build-47-to-48 delta.


## Build 49 — PUSH-inspired interface

Automated: 145 Swift tests pass using the native Linux build system. New coverage checks equipment validation/backup compatibility, filtered unique suggestions, unknown equipment, local calendar workload boundaries, warm-up/draft/deletion exclusion, superset pairing/alternation/rest, unequal set counts, resume/Coach selection and sharing privacy. Opaque palette pairs exceed 7:1 for normal label/action combinations. See TEST_49.log and BUILD_49.log for final execution results.

Phone checks remain unexecuted:

- [ ] Upgrade the 3.3 IPA using Replace while keeping the data container.
- [ ] Visit all five native tabs; open Today → Profile → Settings and navigate back.
- [ ] Verify Coach routes to Program, History and Progress, including from the active logger.
- [ ] Test dark/light, Increase Contrast, Reduce Transparency, smallest supported width and largest accessibility text; read workload and selected-profile labels with VoiceOver.
- [ ] Add/edit/delete equipment profiles, choose All equipment, inspect session equipment, swap an untouched movement and verify a logged movement is protected.
- [ ] Pair/unpair exercises; log A1/B1/A2/B2, inspect rest after the round, test unequal counts, close/resume mid-round and compare Watch/widget suggestions on a provisioned build.
- [ ] Save pairing to future workouts; JSON backup/restore the location and pairing; confirm old history remains intact.
- [ ] Add exercise and use Back from details; verify no second sheet remains behind.
- [ ] Finish a workout; inspect seven-day counts, share summary, cancel sharing and return to the workout/history.


## Build 50 — Coach action parity

Automated: 157 Swift tests pass; explicit new capability schemas, mutation dispatch, bad/stale targets, privacy, JSON persistence, atomic action groups, ranked substitutions, authoritative workload comparisons, summary targeting and new local destinations are covered in `CoachParityTests.swift`. Final native cross-build and IPA verification are recorded separately in BUILD_50.log and BUILD_50-artifact.json.

Unexecuted phone acceptance:

- [ ] Use a configured provider to create/edit/select/delete equipment locations; confirm cancellation and stale-profile rejection.
- [ ] Read session equipment, obtain location-filtered alternatives, swap an untouched movement and verify logged movements remain protected.
- [ ] Pair/unpair via Coach for this session and for future workouts; change the session before applying a prepared pair and confirm rejection.
- [ ] Compare Coach's seven-day workload with Today/Progress, including a past end date and another program's history.
- [ ] Open Program/Progress/equipment/session equipment/superset/provider-management destinations, including from the logger.
- [ ] Share an exact workout summary from Coach; cancel, retry and complete through a chosen system destination; check the actual receipt.
- [ ] Upgrade with Replace while preserving the data container; verify existing programs, history, settings and conversations.

## 3.4.0 (51): photo nutrition and persistence audit

- 162 automated tests pass; release iOS compilation and local IPA integrity verified. Evidence: TEST_51.log, BUILD_51.log, BUILD_51-artifact.json.
- Nutrition flow/source design review: Food-Photo-Nutrition.md. Separate persistence/relationship audit: Database-Audit-51.md.
- Device acceptance pending: Coach photo → Analyze → review breakdown → Save exactly once; Nutrition Add photo → edit values/date → Save; add Calcium/mg and reanalyze; cancel picker/request; unsupported image model and offline errors; disable sharing mid-request; restart/reopen and backup/restore custom nutrient data; verify large Dynamic Type and VoiceOver. Test one real request with each configured provider that the owner intends to use. Estimates need comparison against known portions/labels; automated tests do not establish nutritional accuracy.

## 3.4.1 (52): input sources and saved-data corrections

- 174 Swift tests pass; ARM64 iOS release and package integrity checked. Evidence: TEST_52.log, BUILD_52.log, BUILD_52-artifact.json.
- Source review and exact CRUD/Coach coverage matrix: Saved-Data-Editing.md.
- iPhone acceptance pending: Take Photo authorization/denial/cancel/capture, Photos cancel/select, local and cloud Files security access/cancel/unreadable data, all sources → preview → Analyze → editable Save.
- Device editing checks: old workout → edit reps/weight/form/warm-up/actual movement/per-leg targets/date/recovery → Save; check History, Progress, PRs, workload and next-session suggestions; staged edits → Cancel; remove a set/exercise/whole log; close/reopen; custom nutrient rename/unit convert/delete; exact older measurement edit; library edit/remove/re-add; rename/delete a chat; use Add program from the data manager.
- Exercise reviewed Coach actions for the same operations, with stale form/action failures, exact UUID targets and a log with more than 60 sets. Ensure counts/next page positions locate older sets.
- Paid-model image quality, device accessibility/rendering, camera hardware, cloud-file providers, native Apple integrations and account synchronization were not run on this Linux host. Existing exported files and Apple Health copies are not rewritten by local history corrections.

## Production finish R0 — My Workout Test 3.4.1 (53)

Local status: **BUILT**, not owner-verified. `scripts/check.sh` passed: **198 Swift tests**, **20 Python tool tests**, separate Debug test and production Release iOS builds, source-warning checks, high-confidence embedded-secret scan, **18** calculated opaque text-token contrast pairs, and both IPA identity/CRC/SQLite/ad-hoc code-page checks. **288** source hints are heuristic review locations, not verified defects or accessibility passes. The three-year host benchmark actually ran in the full suite and wrote performance.json. Evidence: `/home/user/Documents/ChatGPT/Gym App/docs/quality/evidence/check-20261127T102951Z`.

Test IPA: `dist/MyWorkout-Test-R0-b53.ipa`, bundle `com.myworkout.traininglog.test`, SHA-256 `1590cb07789701aa7133b60606ce0abe7c936c99337bbdb2a7903e7a995a44b2`. Source checkpoint: db4003a on finish/production. Test Lab and fixture markers are absent from production Release. Test namespaces cover data/preferences/credentials, shared-container access, notification commands and App Intents; HTTP/native services are disabled for the test target. The evaluated manifest proves the isolation condition is Debug-only across app/Core/system. Actual LiveContainer installation/isolation needs owner confirmation.

R0 handover: `docs/quality/rounds/R0/TEST-SHEET.md`, `RESULTS.md`, `ARTIFACT.json`, `screenshots/`. **25 checks, about 35–45 minutes.** All R0 owner results are **NOT RUN**; no screenshots have been supplied or inspected. No physical-device, rendered UI, accessibility or live-account result is inferred from compilation. The production-check artifact is intermediate and must not replace the real app.
