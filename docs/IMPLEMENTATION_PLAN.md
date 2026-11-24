# My Workout 3.1 — Implementation Plan

Audience: an AI coding agent (including a small model). Follow this file literally, top to bottom. Do not skip phases. Do not "improve" the design. When this plan and the code disagree, record the difference in `docs/PLAN_DEVIATIONS.md` and take the more conservative option (smaller change, backward compatible).

Target version: **3.1.0** (current: 3.0). Output IPA: `dist/MyWorkout-3.1.ipa`.

---

## 0. How to use this plan

### 0.1 Rules for the executing agent
1. Work **one task at a time**, in order. A task is `P<phase>-T<number>`.
2. Every task has **Do** and **Done when**. A task is finished only when every "Done when" line is true and you have run the checks in 0.3.
3. Never leave the tree red. If the build or tests fail, fix them before starting the next task.
4. Commit after every task: `git commit -m "P3-T2: <short title>"`. Work on branch `feature/v3.1`.
5. Do not add third-party dependencies. Use Apple frameworks and `URLSession` only (the Linux xtool build must keep working).
6. Do not change the Swift language mode, the project structure, or the build commands.
7. Do not refactor code that a task does not mention.
8. Code blocks in this plan marked **Reference** show intent and exact shapes. Adapt names to `docs/CODEMAP.md` (created in Phase 0). Code blocks marked **Verbatim** must be copied exactly (prompts, JSON formats, glossary text, endpoint URLs).
9. Never invent data. No placeholder arrays, no sample numbers, no "TODO later" in shipped paths. Empty states are shown instead of fake data.
10. If something in this plan is impossible in the codebase, do not improvise a large workaround. Write the problem into `docs/PLAN_DEVIATIONS.md`, implement the smallest safe fallback described in the task, and continue.

### 0.2 Decisions already made (the product owner can veto these before work starts)
| # | Decision |
|---|----------|
| D1 | "Google login" = sign in with a Google account and store the **Full backup JSON in the account's private Google Drive app-data folder** (`appDataFolder`, scope `drive.appdata`). It is a backup/restore feature, not a login wall; the app works signed out. |
| D2 | "Change the workout of a day" works for **today and any future date**. Past dates are history and are not editable. Doing a different workout today moves the cycle to the step after the one you actually did. |
| D3 | The CSV in Settings is currently export-only. Because you asked how CSV must be structured "so it can be restored", this plan **adds History CSV import (merge, never replace)**. |
| D4 | API keys are **never** exported, backed up, synced, logged, or sent anywhere except to the provider they belong to. Provider settings (name, type, URL, model) are included in backups; keys are not. Chat conversations stay local only. |
| D5 | The AI gets data by **context injection** (a compact JSON block rebuilt on every request), not by function calling. This works the same on every provider. |
| D6 | AI plan changes are applied **all-or-nothing**, only to the active program's **future** workouts, with a one-level **Undo**. |
| D7 | "there should be working too" in the Insights request is read as: **a per-exercise progress chart** (strength trend for any lift you choose). |
| D8 | Calories are stored as **multiple entries per day** (meals/snacks) that add up. Each entry is either "calories only" or "protein/carbs/fat breakdown". |
| D9 | Chat replies are **non-streaming first** (typing indicator). Streaming is an optional last task (P13-T3). |
| D10 | The source code was not available when this plan was written. Phase 0 maps it. Nothing else in the plan names a source file. |
| D11 | Extra exercises added during a workout are **logged and counted** (history, volume, PRs, muscle coverage) but **do not change the planned-set target** (same behaviour as the existing optional core work). |

### 0.3 Checks to run after every task
```bash
swift test                      # use `swift test --build-system native` if SwiftBuild sockets fail
APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_IOS_SDK_VERSION=<installed> xtool dev build --configuration release --ipa
git status --short              # only files for this task should be modified
```
Then run the task's "Done when" list. The UI cannot be run on Linux, so UI tasks also require the manual checks listed in Appendix G for that phase; write the result of each manual check you cannot run as `NOT RUN (needs device)` in `docs/QA_LOG.md`. Never write `PASS` for something you did not run.

### 0.4 Global engineering rules (apply to every phase)
- **Two storage backends.** The README says the LiveContainer/Linux build uses local SQLite and the native build uses SwiftData. Every new persisted thing in this plan must work in **both**. Put logic in the shared domain/repository layer; implement each new store in both backends; add the migration in both.
- **Additive migrations only.** Never rename or delete existing columns/fields. New JSON keys are optional and decoded with `decodeIfPresent`. A 3.0 backup must still restore in 3.1 (test in P1-T2).
- **Dates.** Calendar days are stored as local-day strings `yyyy-MM-dd` ("DayKey"). Never compare days with `Date ==`, never build day keys from UTC/ISO8601 formatting, never use `TimeZone(identifier: "UTC")` for day math. Some time zones have non-whole-hour offsets, so day logic must use `Calendar.current` components only. Use this helper everywhere new code needs a day:

**Reference** (adapt the file location to CODEMAP):
```swift
enum DayKey {
    static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
}
```
- **Numbers typed by the user** (weight, calories, grams) go through the **existing** measurement number parser (decimal comma, local numerals). Do not write a second parser.
- **Testable logic lives in pure functions** (no UI, no networking) so `swift test` covers it. UI files stay thin.
- **No work on the main thread** that touches the network, JSON of large size, or the database in bulk. Use the project's existing concurrency pattern.
- **Accessibility:** every new control has a VoiceOver label; every new chart has an `accessibilityLabel` summarizing it and `accessibilityChartDescriptor` if the chart framework supports it; text uses Dynamic Type styles, no fixed font sizes.
- **Empty, loading and error states** are required for every new screen (text for each is given in the task or must be short, plain and honest).
- **Strings** are written in plain English. No emojis in UI text.

---

## 1. Requirement → task map (use this to confirm nothing is missed)

| # | Requirement from the request | Tasks |
|---|---|---|
| 1 | "Project from step 1" and start date do not save (Next four weeks) | P1 |
| 2 | Google login to save data to Google | P9 |
| 3 | Change the workout of today or any other day | P2 |
| 4 | Add a custom exercise to any session (e.g. hyperextension on a pull day) while logging today | P3 |
| 5 | Insights graphs wrong; better graphs; per-exercise progress; no dummy data | P5 |
| 6 | Training guide explains the app's buzzwords | P6 |
| 7 | Settings shows how JSON and CSV must be structured to be restored | P7 |
| 8 | Small muscle-target info on every exercise | P4 |
| 9 | Add AI providers (Gemini, Claude, GPT, OpenAI-compatible), model list fetched online + manual, API keys, many providers, one active, switch from chat | P10 |
| 10 | AI Chat tab with all app data (minus private data), coach skill, reference to top trainers' principles | P11 |
| 11 | AI suggests plan changes; app detects them; Apply button; format enforced via prompt and a second-pass fallback | P12 |
| 12 | Calorie tracking with breakdown (fat/carb/protein) or direct calories | P8 |
| 13 | Very smooth UI, everything works, multiple checks and reviews | P13 + review gate after every phase |

Phase order: **0 → 1 → 2 → 3 → 4 → 5 → 6 → 7 → 8 → 9 → 10 → 11 → 12 → 13**. (Do P8 before P11/P12 because the AI reads nutrition data.)

---

## Phase 0 — Discovery and safety net (no feature code)

### P0-T1: Create the branch and baseline
**Do**
1. `git checkout -b feature/v3.1`.
2. Run the 0.3 checks on the untouched code. Record the exact commands that worked, plus Swift and SDK versions, in `docs/BUILD_NOTES.md`.

**Done when:** build and tests pass (or the already-failing tests are listed in `docs/BUILD_NOTES.md` as "pre-existing failures").

### P0-T2: Write `docs/CODEMAP.md`
Search the code and fill **every row** below with real file paths and type/function names. If a row does not exist in the code, write `MISSING` and explain.

| Key | What to find |
|---|---|
| `storage.sqlite` | SQLite store, schema creation, migration mechanism, current schema version |
| `storage.swiftdata` | SwiftData `@Model` types, migration mechanism, container setup |
| `repo` | The protocol/class both backends implement (the repository layer) |
| `program.model` | Program, step, exercise types (fields: title, focus, notes, variant, sets, repsMin, repsMax, restSeconds, category, perLeg, muscleGroups) |
| `program.builtin` | The built-in Strength and Size template definition |
| `program.editor` | Program/step/exercise editing code and the "edits apply to future workouts" logic |
| `cycle.advance` | The function that decides the next cycle step after a session, including recovery-step skip, closure days, extra rest day, 2-week gap prompt |
| `cycle.projection` | "Next four weeks" projection logic and its screen |
| `today.view` | The Today screen |
| `cycle.view` | The Cycle screen (session browser) |
| `logger.view` | The workout logger screen and its view model |
| `logger.swap` | Exercise swap code |
| `logger.core` | Optional core work code (Cable Crunch / Hanging Knee Raise) |
| `session.model` | Session, logged set, recovery record types; the "one completed session per day" rule |
| `history.view` | History list and entry detail |
| `insights.view` | Insights screen; each existing chart; the code computing muscle coverage, workout volume, personal records |
| `insights.e1rm` | The estimated one-rep-max formula in use (copy it into CODEMAP) |
| `muscle.vocab` | The full list of muscle-group names the app already uses |
| `body.metrics` | Body measurement model, number parser, form |
| `settings.view` | Settings screen and sub-screens (Programs, Backups and exports) |
| `export.*` | Program JSON, history CSV, history JSON, history PDF, full backup JSON encoders and the restore code; copy the **current CSV header line** and the **top-level keys of the full backup JSON** into CODEMAP |
| `guide.view` | The built-in training guide screen and its content source |
| `tabs` | The tab bar definition (currently Today, Cycle, History, Insights) |
| `state.settings` | Where "stored training settings" live (deload interval, closure days, etc.) |
| `net` | Any existing networking code (probably none) |
| `concurrency` | The project's pattern (actors, `@MainActor`, `@Observable` vs `ObservableObject`) |
| `tests` | Test targets and helpers |

**Done when:** `docs/CODEMAP.md` has zero empty cells. Every later task refers to rows by key (e.g. "see CODEMAP `cycle.projection`").

### P0-T3: Create regression fixtures **before any change**
**Do**
1. From the unchanged app code, generate and save `Tests/Fixtures/backup-v3.0.json` (a Full backup with at least: 3 sessions with sets, 1 recovery day, 3 body measurements, 1 custom program). Use the real encoder in a test helper; do not hand-write it.
2. Add test `testRestoreV30Backup` that restores that file and asserts counts (sessions, sets, measurements, programs) equal the fixture's counts. It must pass now and in every later phase.
3. Save `Tests/Fixtures/history-v3.0.csv` the same way (real exporter output) for P7.

**Done when:** the new test passes on the untouched code.

### P0-T4: Bug diagnosis notes (read, do not fix yet)
Create `docs/DIAGNOSIS.md` answering these with file/line evidence:
1. Why does "Project from step 1" not persist? (Check: state held in `@State` only; settings never written; value written but never read back; toggle bound to a temporary copy; sheet dismissed before commit.)
2. Why does the projection start date not persist? (Same checks, plus date stored as `Date` and compared with `==`, or time-zone/day-boundary bug.)
3. For each existing Insights chart: what data does it read, what does it compute, and what is wrong against the spec in the Feature Guide ("weight × reps; per-leg counts both legs; warm-ups excluded; deload distinguished")? List every discrepancy found. Check these likely causes: bucketing by session vs by day vs by week; warm-ups included; per-leg not doubled; kg vs lb mismatch; deload not flagged; sorted wrong direction; zero-value points drawn; hard-coded or sample arrays; axis domain wrong; days built with UTC.

**Done when:** `docs/DIAGNOSIS.md` exists and cites code for each answer.

**REVIEW GATE 0:** run `git diff --stat` — only `docs/` and `Tests/Fixtures/` and one test file changed.

---

## Phase 1 — Fix "Next four weeks" persistence

Goal: the projection start date and the "from current step / from step 1" choice are saved, survive app restarts, and drive the projection.

### P1-T1: Persisted projection settings
**Do**
1. In the stored training settings (CODEMAP `state.settings`) add two optional fields:
   - `projectionStartDayKey: String?` (`yyyy-MM-dd`; nil means "today")
   - `projectionStartMode: String` — exactly `"current"` or `"step1"`; default `"current"`.
2. Add them to the SQLite migration and the SwiftData model (additive; default values).
3. Include both fields in the Full backup JSON as optional keys `projectionStartDayKey` and `projectionStartMode` under the existing stored-settings object.

**Done when:** a unit test writes both values through the repository, creates a new repository instance on the same store, and reads the same values back — in both backends.

### P1-T2: Wire the projection screen to the settings
**Do** (CODEMAP `cycle.projection`)
1. On appear, load both settings. Date picker shows `projectionStartDayKey` (or today). Mode control shows the saved mode.
2. On every change of the date or mode, write to the repository immediately (no Save button needed). Do not hold the value only in `@State`; bind to the view model that writes through.
3. Recompute the projection from the saved values using the existing projection function. Do not change its algorithm.
4. A start date earlier than today is not allowed: clamp to today and show the text "Start date can't be in the past."
5. Add a "Reset to today" button that sets `projectionStartDayKey = nil`, mode `"current"`.
6. If the saved start day is now in the past (app reopened later), silently treat it as today but keep the saved mode.

**Done when**
- Unit test: set mode `step1` and a future date; rebuild view model from a fresh repository; projected list starts at step 1 on that date (assert the first 3 projected entries).
- Unit test: past saved date → projection starts today.
- Unit test: `testRestoreV30Backup` still passes (new keys are optional).
- Manual (Appendix G-1): change date and mode, force-quit, reopen → both still set.

**REVIEW GATE 1:** reread the diff; confirm no `@State`-only storage of these two values remains; confirm the Full backup export includes the keys and a 3.0 backup without them still restores.

---

## Phase 2 — Change the workout for today or any future day

### P2-T1: Day override model
**Do**
1. New persisted entity `DayPlanOverride { dayKey: String (unique), stepIndex: Int, createdAt: Date }` in both backends. `stepIndex` indexes the active program's steps (workout steps and rest steps are both allowed).
2. Repository functions: `overrides() -> [DayPlanOverride]`, `setOverride(dayKey, stepIndex)`, `clearOverride(dayKey)`, `purgeOverrides(before dayKey)` (deletes overrides older than today; call on app launch).
3. Add `dayPlanOverrides: [{dayKey, stepIndex}]` as an optional key in the Full backup JSON.
4. Overrides are tied to the program: when the active program changes, delete all overrides (confirm in the same dialog that already warns about switching programs, or silently if none exist).

**Done when:** tests for set/overwrite/clear/purge pass in both backends; backup round-trip keeps overrides.

### P2-T2: "Today's workout" resolution rule
**Do** a single pure function (put it next to `cycle.advance`):
```
resolveWorkout(for dayKey, cycleState, overrides) -> stepIndex
  if override exists for dayKey -> override.stepIndex
  else -> the existing natural cycle logic for that day (unchanged)
```
Completing a session for step `k` (override or natural) sets the cycle's current step to `advance(from: k)` using the **existing** `cycle.advance` function. Do not write a second advance function.

**Done when:** tests: (a) no override → identical to current behaviour (run the existing cycle tests); (b) override step 6 today, complete it → current step becomes the successor of 6 by the existing rule; (c) override to a rest step, complete as recovery → same as existing recovery completion; (d) override ignored when the day already has a completed training session.

### P2-T3: UI on Today
**Do** (CODEMAP `today.view`)
1. Add a button "Change workout" under the session card. Hidden when today's training session is completed.
2. It opens a sheet listing every step of the active program: `Step number · title · focus · working sets`, plus the rest steps. The currently resolved step is marked "Selected". A final row "Back to program order" clears today's override (only if one exists).
3. If an unfinished session exists for today, show it first with text: "You have an unfinished workout. Finish or discard it before changing today's workout." and disable selection.
4. Selecting a step saves the override, dismisses the sheet, and Today immediately shows the new session (title, focus, exercises, sets).
5. The Today card shows a small label "Changed from <original title>" when an override is active.

**Done when:** manual checks G-2a to G-2d (Appendix G) written in QA log; view-model test asserts selecting a step updates the displayed session.

### P2-T4: Plan another day
**Do** (CODEMAP `cycle.projection`)
1. In the Next-four-weeks list, each future workout day row gets a "Change" action (swipe action and a trailing button). It opens the same step-picker sheet. Selecting saves a `DayPlanOverride` for that `dayKey`.
2. The projection function must honour overrides: for an overridden day use the override step, and **days after it continue from the successor of that step** (same `cycle.advance`). Add `isOverridden: Bool` to each projected row and show the label "Planned change".
3. A row with an override shows "Clear" to remove it.
4. Closure days (gym closed) cannot take an override; the row's Change action is disabled with the caption "Gym closed".
5. Past days have no Change action.

**Done when:** tests: overriding day 3 changes day 3 and re-flows days 4+; clearing restores the original list; closed days are not overridable; a persisted override survives a repository reload.

**REVIEW GATE 2:** read the diff for the string `Date()` comparisons in new code (must be none); confirm `cycle.advance` has exactly one implementation.

---

## Phase 3 — Add any exercise to today's workout (extras)

Example: on a Pull day you also did Hyperextension. While logging, add it.

### P3-T1: Exercise catalog
**Do**
1. Create a Swift source file `ExerciseCatalog.swift` (NOT a bundled resource; resource bundling is unreliable in LiveContainer builds) with a static array of `CatalogExercise { name, category ("compound"|"isolation"), muscleGroups: [String], perLeg: Bool }` using the data in **Appendix F**.
2. Map every muscle name in Appendix F to the app's existing vocabulary (CODEMAP `muscle.vocab`). If a name does not exist, use the nearest existing name. Never add a new muscle group.
3. Add `CatalogLookup.find(name:)`: case-insensitive, trims whitespace, ignores "dumbbell/barbell/cable/machine" prefix differences only when an exact match fails.

**Done when:** test asserts the catalog has no duplicate names, every muscle name is in `muscle.vocab`, and `find("hyperextension")` returns the Hyperextension entry.

### P3-T2: Session extras data model
**Do**
1. A session may hold extra exercises: `extraExercises: [{ id, name, category, muscleGroups, perLeg, repsMin?, repsMax?, restSeconds }]` stored with the session (both backends; additive). Logged sets for an extra reference the extra's id like planned exercises reference theirs. If the optional-core code (CODEMAP `logger.core`) already stores "added exercises", reuse that mechanism instead of creating a new one and write `reuse` in `docs/PLAN_DEVIATIONS.md`.
2. Extras do not count toward planned-set progress or "finish early" eligibility (finish-early still requires at least one planned working set).
3. Extras **do** count for: History (shown with an "Extra" tag), workout volume, muscle coverage, personal records, CSV/JSON/PDF exports, Full backup.
4. Export formats gain an optional boolean column/key `isExtra` (CSV: append as the **last** column; JSON: optional key). Do not reorder existing CSV columns.

**Done when:** tests: logging a set on an extra appears in volume and exports; planned-set count unchanged; 3.0 backup restores.

### P3-T3: "Add exercise" UI in the logger
**Do** (CODEMAP `logger.view`)
1. At the bottom of the exercise list add the button "Add exercise".
2. Sheet content, in this order:
   - Search field (searches the catalog + exercises of the active program + previously logged custom names).
   - Results list; each row shows name and a muscle caption (see P4).
   - "Create custom exercise" row when the search text matches nothing exactly.
3. Custom exercise form: Name (required), Category (Compound/Isolation, default Isolation), Muscle groups (multi-select from `muscle.vocab`, **at least one required**), Per-leg toggle, Rest time (default by category: compound 2:30, isolation 1:15), Rep range optional.
4. Toggle "Also add to this program for future workouts" (default off). When on, append the exercise to the **current step** of the active program through the existing program-editing code with 3 sets and the entered or default rep range (8–12 if none).
5. Picking a catalog exercise pre-fills category, muscles and per-leg.
6. After Add, the new exercise appears at the bottom of the logger, expanded, with the normal set-logging controls and rest timer.
7. Block adding when the same exercise name is already in the session (show "Already in this workout").
8. Works while a session is in progress and survives closing/reopening the session.

**Done when:** manual checks G-3a to G-3d; unit test for form validation (no muscles → cannot save; duplicate → blocked).

**REVIEW GATE 3:** do the Hyperextension scenario end to end in tests: add extra → log set → finish → appears in History with "Extra", counted in volume.

---

## Phase 4 — Muscle target info on every exercise

### P4-T1: Muscle caption helper
**Do**
1. Pure function `muscleCaption(for exercise) -> String?`: uses the exercise's `muscleGroups`; if empty, falls back to `CatalogLookup.find(name:)`; if still none returns nil. Output joined with " · " (example `Back · Lower Back · Glutes`), max 3 names shown then "+N".
2. Accessibility text: "Targets back, lower back and glutes."

**Done when:** unit tests for 0, 1, 3, 5 muscles and fallback.

### P4-T2: Show it everywhere an exercise appears
Show a one-line secondary caption (footnote style, secondary color, single line, truncating) directly under the exercise name in:
- Logger (exercise header, collapsed and expanded)
- Cycle session detail
- Next-four-weeks preview only if it lists exercises
- History entry detail
- Add-exercise sheet rows
- Swap search results

If an exercise has no muscle info, show a tappable caption "Set muscles" that opens the muscle multi-select and saves via the existing program-edit path (for planned exercises) or the session extra (for extras).

**Done when:** manual check G-4; snapshot-free test: view models expose `muscleCaption` for each of the listed contexts.

**REVIEW GATE 4:** grep the diff for hard-coded muscle strings outside `ExerciseCatalog.swift`; there must be none.

---

## Phase 5 — Insights rebuilt with real data

### P5-T1: Pure calculator
**Do**
1. Create `InsightsCalculator` (a pure type, no UI imports, no Charts import) with functions below. All read from repository query results passed in as arguments (so tests need no database).
   - `volumePerWorkout(sessions) -> [VolumePoint]` — per completed session: `sum(weight * reps)` over working sets (warm-ups excluded); per-leg sets count both legs (reps × 2); sets without weight contribute 0 and are counted separately as "bodyweight sets"; `isDeload` flag carried.
   - `volumePerWeek(sessions, calendar) -> [WeekVolume]` — weeks start on `calendar.firstWeekday`; weeks with no sessions inside the shown range are included with value 0 **only between the first and last session**, not before the first.
   - `exerciseProgress(sessions, exerciseName) -> [ProgressPoint]` — per session containing the lift: best estimated one-rep max using the **existing formula** (CODEMAP `insights.e1rm`; do not change it), the top working weight, and the reps at that weight. Only weighted, working, good-form sets, from regular (non-deload) sessions, consistent with the Personal records rule. Linked swaps follow the existing history-link rule.
   - `weeklySessions(sessions)` — sessions per week.
   - `muscleCoverage(...)` — keep the existing function; add tests only.
   - `nutritionDaily(entries, days)` and `bodyTrend(measurements)` — daily totals and ordered series (for P8).
2. Delete every hard-coded, sample or placeholder data array in insights code. Add a test that scans Insights source files for the identifiers `sample`, `mock`, `dummy`, `placeholder` (case-insensitive) and fails if found in non-test code.
3. Fix each discrepancy listed in `docs/DIAGNOSIS.md` and add one test per fix.

**Done when:** hand-calculated fixtures pass. Include this exact test: 3 working sets 100 kg × 5, 1 warm-up 60 kg × 10, 1 per-leg set 20 kg × 10 (per-leg) → volume = 3×500 + (20×10×2) = 1900; warm-up excluded.

### P5-T2: Charts
**Do** (CODEMAP `insights.view`)
1. Use **Swift Charts** (`import Charts`). If it fails to compile or link in the xtool Linux build, stop, note it in `docs/PLAN_DEVIATIONS.md`, and draw the same charts with `Canvas` using the same data types. Do not leave a half-working mix.
2. Charts, top to bottom:
   | Chart | Type | Data | Notes |
   |---|---|---|---|
   | Training volume | Segmented control **Per workout / Per week**. Bars. | `volumePerWorkout` / `volumePerWeek` | Deload bars use a different color **and** a pattern/label (not color alone). Y axis "kg". Last 12 weeks or last 20 workouts. Tap a bar to show the date and value in a callout. |
   | Lift progress | Line + points | `exerciseProgress` | Picker of lifts that have at least one logged set (sorted by most recently logged). Metric toggle: Estimated 1RM / Top weight. Shows "Log this lift in at least 2 workouts to see a trend." when fewer than 2 points. |
   | Training consistency | Bars | `weeklySessions` | Target line = number of workout steps in the program that fall in a week (compute from program; if unknown, no target line). |
   | Muscle coverage | Horizontal bars (planned vs done) | existing | Highlight groups trained in fewer than two sessions with the existing rule. |
   | Personal records | List | existing | Unchanged. |
   | Body metrics | One line chart per metric | measurements | Y axis does **not** start at zero (use data range ± 5% padding). Show latest, 7-day change. Needs at least 2 points, else the existing "not enough data" text. |
   | Nutrition | Bars (kcal per day, last 14 days) + line (7-day average) + macro split for the selected day | `nutritionDaily` | Appears after P8; build the container now with the empty state "No calories logged yet." |
3. Every chart has: title, one-line subtitle explaining what it shows, an accessibility summary, an empty state, and no animation when Reduce Motion is on.
4. Loading: compute off the main thread; show a `ProgressView` only if it takes more than 300 ms.

**Done when:** manual check G-5; with an empty database every chart shows its empty state and **no fake bars/lines**; with the 3.0 fixture restored, the numbers equal the calculator tests.

**REVIEW GATE 5:** open `docs/DIAGNOSIS.md` and tick each listed discrepancy against a test name. Any unticked item blocks the phase.

---

## Phase 6 — Training guide: buzzword glossary

### P6-T1: Glossary data
**Do**
1. Add `Glossary.swift` with `GlossaryEntry { id, term, short, detail }` containing **exactly** the entries in Appendix E (copy verbatim).
2. For the entry `e1rm`, append one sentence stating the formula actually used, copied from CODEMAP `insights.e1rm` in the form: "This app calculates it as <formula>."

### P6-T2: Glossary UI
**Do** (CODEMAP `guide.view`)
1. Add a section "Glossary" at the end of the training guide with a search field and an alphabetical list (term bold, `short` below). Tapping opens the detail.
2. Add a small info button (`info.circle`) next to these labels that opens the matching glossary entry in a sheet: reps in reserve, good form, warm-up, deload, estimated 1RM, working set, volume, muscle coverage, per-leg.
3. The guide's top says: "Not sure what a word means? See the Glossary at the bottom."

**Done when:** test asserts every `id` referenced by an info button exists; manual check G-6.

**REVIEW GATE 6:** read each definition against the Feature Guide for factual agreement (for example deload = about half the sets rounded up, about 80% of the previous weight suggestion).

---

## Phase 7 — File formats screen and CSV import

### P7-T1: Format examples generated from the real encoders
**Do**
1. Add `FormatExamples` that builds a **tiny sample** (1 program with 2 steps, 1 session with 3 sets, 1 recovery record, 1 body measurement, 1 nutrition entry if P8 done) and encodes it with the **same encoders the exports use**, pretty-printed, keys sorted. Never hand-type the example JSON/CSV.
2. Field documentation: a table in code `FormatDoc { file, fieldPath, type, required, notes }` for every key of: Program JSON, Full backup JSON, History JSON, and every CSV column.
3. Test `testEveryEncodedKeyIsDocumented`: walk the sample JSON recursively, collect key paths, assert each has a `FormatDoc`; and every `FormatDoc.required == true` key exists in the sample. This prevents the screen from drifting from the code.

### P7-T2: Screen
**Do** (CODEMAP `settings.view`)
1. Settings → Backups and exports → "File formats". A segmented picker: Program JSON, Full backup, History JSON, History CSV.
2. Each page: (a) "What it restores" (one paragraph from the table below), (b) the field table, (c) the generated example in monospaced text with Copy and "Share example file" buttons, (d) "Rules" list.

| File | Restorable? | Behaviour |
|---|---|---|
| Program JSON | Yes → Settings → Programs → Import | Adds a new program; never overwrites. |
| Full backup JSON | Yes → Restore full backup | Replaces local data after confirmation. API keys are never included. |
| History JSON | Read-only export (not importable) | Say so plainly: "Use Full backup to restore everything." |
| History CSV | Yes → Settings → Backups and exports → Import history CSV (added in this release) | Merges sessions; never deletes. |

3. CSV rules text (Verbatim): "UTF-8, comma-separated, one row per set. First row must be the header exactly as exported. Use a dot for decimals. Weights are kilograms. Dates are yyyy-MM-dd. true/false for flags. Wrap text containing commas or quotes in double quotes and double any quote inside."

### P7-T3: History CSV import
**Do**
1. Parser: RFC 4180 (quoted fields, escaped quotes, CRLF or LF). Header must match the current exported header (CODEMAP `export.*`) in names; extra trailing columns such as `isExtra` are optional. Unknown extra columns are ignored with a warning.
2. Group rows into sessions by the session identifier column if the export has one; otherwise by `(date, step/workout title)`.
3. Validation per row, with row numbers in messages: date parses; reps integer 0–200; weight 0–1000 or empty; RIR 0–3 or empty; booleans are `true`/`false`. Any invalid row → the import shows the first 20 errors and **applies nothing**.
4. Dedupe: a set is a duplicate if `(dayKey, exerciseName, setIndex, reps, weight)` already exists. Duplicates are skipped.
5. Preview before saving: "N workouts, M sets will be added. K duplicate sets skipped." with Import and Cancel. Import runs in one transaction.
6. Imported sessions do not change the cycle pointer or the one-session-per-day rule beyond refusing a day that already has a **completed** session with different data: such rows are reported as errors "Day already has a workout".
7. Round-trip test: export the fixture history → clear → import the CSV → compare set counts and total volume.

**Done when:** all tests pass, including a malformed-CSV test (unclosed quote, bad date, wrong header) that changes nothing.

**REVIEW GATE 7:** confirm `swift test` includes `testEveryEncodedKeyIsDocumented` and the CSV round-trip.

---

## Phase 8 — Calorie and macro tracking

### P8-T1: Data model
**Do**
1. New entity `NutritionEntry { id: UUID, dayKey: String, createdAt: Date, label: String?, mode: "calories" | "macros", kcal: Double, proteinG: Double?, carbsG: Double?, fatG: Double? }` in both backends (additive).
2. Stored setting `dailyCalorieTarget: Int?` (optional).
3. Rule (**Reference**):
```swift
func kcal(mode: NutritionMode, directKcal: Double?, p: Double, c: Double, f: Double) -> Double {
    switch mode {
    case .calories: return directKcal ?? 0
    case .macros:   return 4 * p + 4 * c + 9 * f
    }
}
```
4. Validation: kcal 0–10,000 per entry; each macro 0–1,000 g; at least one value > 0; label ≤ 40 characters.
5. Full backup JSON gains optional `nutritionEntries` array and `dailyCalorieTarget`. Add a nutrition CSV export "Nutrition CSV" with columns `date,label,mode,kcal,protein_g,carbs_g,fat_g`.

**Done when:** repository tests in both backends; backup round-trip; 3.0 backup still restores.

### P8-T2: UI
**Do**
1. Today screen gets a "Calories" card: total for today in kcal (and protein/carbs/fat grams if any entry has macros), progress against `dailyCalorieTarget` if set, and an "Add" button.
2. Add sheet with a segmented control **Calories only / Breakdown**:
   - Calories only: one numeric field (kcal).
   - Breakdown: protein, carbs, fat (g); the computed kcal shown live under the fields ("= 520 kcal").
   - Optional label ("Lunch"), date picker defaulting to today and allowing past days (not future).
3. Tapping the card opens the day's list: entries with label/time, kcal, macros; swipe to delete; tap to edit; an "Add" button.
4. Settings → Nutrition: set or clear the daily calorie target.
5. Insights nutrition chart (P5-T2) now fills with real data.
6. Use the existing number parser and the same form-error style as body measurements. If saving fails, the form keeps the entries (same behaviour as body measurements).

**Done when:** unit tests for validation and kcal math (`30 p, 50 c, 10 f → 410 kcal`); manual check G-8.

**REVIEW GATE 8:** confirm Today screen still loads quickly with 1,000 entries (test with a generated list in a unit/perf test, not in shipped code).

---

## Phase 9 — Google sign-in and Drive backup

Read Appendix H first. Some setup must be done by the app owner in Google Cloud; the app needs a client ID.

### P9-T1: Configuration and secret storage
**Do**
1. `GoogleConfig.swift` with `clientID`, `clientSecret` (empty strings by default). When empty, the Google section in Settings shows "Google backup isn't set up in this build" and nothing else.
2. `SecretStore` protocol (**Reference**):
```swift
protocol SecretStore {
    func set(_ value: String, for key: String) throws
    func get(_ key: String) throws -> String?
    func remove(_ key: String) throws
}
```
Implementations: `KeychainSecretStore` (service `com.myworkout.secrets`, accessibility `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and `FileSecretStore` (fallback; file in Application Support with `.completeFileProtection`, excluded from backups via `isExcludedFromBackup`). Choose at runtime: try Keychain first; if a write returns `errSecMissingEntitlement` (-34018) or any failure, switch to `FileSecretStore` and remember the choice. This matters because the LiveContainer build is re-signed.
3. This store is used for Google tokens (P9) and AI API keys (P10). Keys are **never** written to the database, UserDefaults, logs, exports or analytics.

**Done when:** tests with an in-memory store; a test that scans the full backup JSON of a fixture with keys stored and asserts no key string appears.

### P9-T2: Device-code sign-in (primary, works in LiveContainer)
Flow:
1. `POST https://oauth2.googleapis.com/device/code` with form body `client_id=<id>&scope=https://www.googleapis.com/auth/drive.appdata openid email`.
   Response fields: `device_code`, `user_code`, `verification_url`, `expires_in`, `interval`.
2. UI shows: the code (large, copy button), "Open google.com/device" button (opens `verification_url`), and "Waiting for approval…". Cancel button.
3. Poll every `interval` seconds: `POST https://oauth2.googleapis.com/token` with `client_id`, `client_secret`, `device_code`, `grant_type=urn:ietf:params:oauth:grant-type:device_code`.
   - `authorization_pending` → keep polling.
   - `slow_down` → add 5 seconds to the interval.
   - `access_denied` → stop, show "Sign-in was cancelled."
   - `expired_token` or `expires_in` elapsed → stop, show "Code expired. Try again."
   - success → `access_token`, `refresh_token`, `expires_in`, `id_token`.
4. Save `refresh_token` and `access_token` + expiry in `SecretStore`. Decode the email from `id_token`'s payload (base64url) **for display in Settings only**. Store it in `SecretStore` too (not in the database, not in backups, never sent to the AI).
5. Token refresh: `POST https://oauth2.googleapis.com/token` with `client_id`, `client_secret`, `refresh_token`, `grant_type=refresh_token`. Refresh when fewer than 120 s remain. On `invalid_grant`: sign the user out locally and show "Google sign-in expired. Please sign in again."
6. Sign out: `POST https://oauth2.googleapis.com/revoke?token=<refresh_token>` (ignore network failure), then remove all stored tokens.

Put the state machine in a pure `GoogleAuthFlow` type driven by an injected `HTTPClient` protocol so tests can simulate every response above.

**Done when:** unit tests simulate pending → pending → success; slow_down; access_denied; expired; refresh success; refresh `invalid_grant`.

### P9-T3: Drive backup and restore
Calls (all with `Authorization: Bearer <access_token>`):
- Find: `GET https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&q=name%3D'myworkout-backup.json'&fields=files(id,modifiedTime,size)`
- Create: `POST https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart` with metadata `{"name":"myworkout-backup.json","parents":["appDataFolder"]}` and the JSON as the media part (`Content-Type: application/json`).
- Update: `PATCH https://www.googleapis.com/upload/drive/v3/files/<id>?uploadType=media` with the JSON body.
- Download: `GET https://www.googleapis.com/drive/v3/files/<id>?alt=media`

**Do**
1. `DriveBackupService.backUpNow()`: build the Full backup JSON with the **existing** encoder; find the file; update if found else create; store `lastGoogleBackupAt`.
2. `restore()`: download, show "Backup from <modifiedTime>. Replace data on this device?" (Replace / Cancel), run the **existing** restore function. Never merge.
3. Auto backup: Settings toggle "Back up automatically" (default off). When on, back up (a) after a workout is completed, (b) when the app goes to background if data changed since the last backup, debounced to at most one upload per 2 minutes. Failures are silent except for a "Last backup failed" status line with a Retry button. Never block the UI.
4. Settings → Backups and exports → "Google": signed-out state (Sign in), signed-in state (email, last backup time, Back up now, Restore from Google, Auto toggle, Sign out). Show progress and plain errors: offline → "You're offline."; 401 after refresh → sign-in expired text; 403/quota → "Google Drive refused the request."
5. The uploaded JSON must pass `testNoSecretsInBackup` (no API keys, no tokens, no email).

**Done when:** tests with a fake HTTP client for create path, update path, restore path, 401-then-refresh-then-retry-once, offline error. Manual G-9.

### P9-T4 (optional, only after device-code works on a real device): browser sign-in with PKCE
Use `ASWebAuthenticationSession` with an iOS-type OAuth client and the reversed-client-ID callback scheme. Gate behind a runtime check; if the callback never returns inside LiveContainer, keep device-code as the only method. Do not start this task if time is short.

**REVIEW GATE 9:** search the repo for `client_secret`, `refresh_token`, `access_token`: they may appear only in the auth code, the tests, and `GoogleConfig`.

---

## Phase 10 — AI providers in Settings

### P10-T1: Data model
**Do**
1. `AIProvider { id: UUID, name: String, kind: "openai" | "anthropic" | "gemini" | "openai_compatible", baseURL: String, model: String, isActive: Bool, cachedModels: [AIModel], modelsFetchedAt: Date? }` stored in the database (**without the key**). The API key is stored in `SecretStore` under `ai.key.<id>`.
2. `AIModel { id: String, displayName: String?, created: Date? }`.
3. Presets (Verbatim base URLs):
   | Preset | kind | baseURL |
   |---|---|---|
   | OpenAI | openai | `https://api.openai.com/v1` |
   | Anthropic (Claude) | anthropic | `https://api.anthropic.com` |
   | Google Gemini | gemini | `https://generativelanguage.googleapis.com` |
   | OpenRouter | openai_compatible | `https://openrouter.ai/api/v1` |
   | Custom (OpenAI-compatible) | openai_compatible | user-entered, must start with `https://` |
4. Rules: any number of providers; **exactly one** may be active (`setActive` clears the others in one transaction); deleting the active provider leaves none active; deleting a provider deletes its key.
5. Backups include providers (without keys); after restoring, a provider with no key shows "Key needed".

**Done when:** repository tests for single-active, delete, backup round-trip; test that no key appears in backup JSON.

### P10-T2: Model listing
See **Appendix A** for exact URLs. Implement `ModelListing` with this order and nothing else:
1. **Live list from the provider** using the user's key (the models that account can actually use).
2. If that fails (no key yet, network, 4xx/5xx): **models.dev** public catalog `https://models.dev/api.json` (open source, no key) filtered by the provider id (`openai`, `anthropic`, `google`). Parse defensively: the file is a dictionary keyed by provider id; each provider has a `models` dictionary; read `name`, `release_date`/`last_updated`, `status`. Skip entries marked `deprecated`. If the shape is not as expected, return an empty list instead of crashing.
3. For `openai_compatible` presets and OpenRouter use `GET {baseURL}/models`; OpenRouter's list needs no key.
4. **Manual entry is always available**: a text field "Model ID" with the helper text "Paste any model ID your provider supports."
5. Sorting: newest first by `created` / `release_date`; otherwise by id descending. De-duplicate by id.
6. Filtering for chat use (the "Show all models" toggle off): OpenAI — hide ids containing `embedding`, `whisper`, `tts`, `dall-e`, `moderation`, `image`, `realtime`, `transcribe`, `audio`, `davinci`, `babbage`; Gemini — keep only models whose `supportedGenerationMethods` contains `generateContent`; Anthropic and OpenRouter — keep all.
7. Cache the result in `cachedModels` with `modelsFetchedAt`; auto-refresh when older than 24 hours **only when the user opens the model picker**; "Refresh" button forces a refresh.
8. Pagination: follow `nextPageToken` (Gemini) / `has_more` + `last_id` as `after_id` (Anthropic) until done or 1,000 models.

**Done when:** tests with fake HTTP responses (recorded JSON in test code from the shapes in Appendix A) for each provider, including pagination, filtering, models.dev fallback, malformed JSON → empty list, and 401 → error message "The key was rejected."

### P10-T3: Settings UI
**Do** (CODEMAP `settings.view`)
1. Settings → "AI Coach": list of providers (name, model, Active badge, "Key needed" badge). "Add provider" button. Tap to edit; swipe to delete.
2. Add/Edit form: Preset picker, Name, Base URL (editable only for Custom), API key (secure field with show/hide; saved to `SecretStore`; on edit shown as "••••••••" with "Replace key"), Model (picker of fetched models with search + "Enter model ID manually"), "Fetch models" button with status text ("42 models · updated just now"), "Use this provider" switch (makes it the active one).
3. A "Test connection" button: sends one tiny chat ("Reply with OK") using the chosen model; shows success or the mapped error text (P11-T1).
4. Section "Data shared with the Coach": four toggles — Workouts, Body measurements, Nutrition, Program. All default on **after** the one-time consent sheet (P11-T3). Text: "Your name, email, Google account, passwords and API keys are never shared."
5. Section "Reference notes": add notes with a title and pasted text (≤ 8,000 characters each, ≤ 3 enabled at once) that are added to the Coach's instructions. Helper text: "Paste a section from a book, article or program you trust."

**Done when:** manual G-10; unit test for form validation (https required for Custom; name required; model required to activate).

**REVIEW GATE 10:** confirm keys never appear in any `print`, `os_log`, error text or JSON.

---

## Phase 11 — Coach chat tab

### P11-T1: Provider clients
Implement `ChatClient` with one function:
```swift
func send(system: String, messages: [ChatTurn]) async throws -> String   // ChatTurn { role: .user/.assistant, text }
```
One adapter per kind. Exact request/response shapes are in **Appendix A**. Rules:
- Timeout 120 s. Support cancellation (`Task.cancel`).
- Do **not** send `temperature` or `max_tokens` to OpenAI-kind providers (newer models reject them). Anthropic requires `max_tokens`; send `4096`.
- Error mapping (user-facing text): 401/403 → "The provider rejected the API key."; 404 → "That model isn't available for this key."; 429 → "Rate limit reached. Wait a moment and retry."; 5xx → "The provider had a problem. Retry."; offline → "You're offline."; timeout → "The request timed out."; decoding failure → "The reply couldn't be read." Never show raw response bodies that might echo the key.
- Anthropic requires messages to alternate user/assistant and start with user: before sending, merge consecutive same-role turns and drop a leading assistant turn.

**Done when:** tests with fake HTTP for each adapter's success and each mapped error.

### P11-T2: Context builder (allowlist, not blocklist)
**Do**
1. `CoachContextBuilder.build(settings) -> String` constructs a `Codable` struct from **explicitly listed** fields and encodes it compactly. It never serializes whole database models.
2. Shape (**Verbatim** keys):
```json
{
  "today": "yyyy-MM-dd",
  "units": {"weight": "kg", "waist": "cm", "energy": "kcal"},
  "program": {"name": "", "deloadIntervalWeeks": 0, "closureDays": [],
    "steps": [{"index": 0, "title": "", "focus": "", "exercises": [
      {"name": "", "sets": 0, "repsMin": 0, "repsMax": 0, "restSeconds": 0,
       "category": "compound|isolation", "perLeg": false, "muscleGroups": []}]}]},
  "cycle": {"currentStepIndex": 0, "currentStepTitle": "", "deloadActive": false},
  "recentSessions": [{"date": "", "step": "", "deload": false, "energy": null, "soreness": null,
    "exercises": [{"name": "", "extra": false, "sets": [{"reps": 0, "kg": 0, "rir": null, "warmup": false, "goodForm": true}]}]}],
  "weeklySummary": [{"weekStart": "", "sessions": 0, "workingSets": 0, "volumeKg": 0}],
  "personalRecords": [{"exercise": "", "e1rmKg": 0, "date": ""}],
  "muscleCoverage": [{"muscle": "", "plannedSets": 0, "loggedSets": 0, "sessions": 0}],
  "bodyMetrics": [{"date": "", "weightKg": null, "waistCm": null, "bodyFatPct": null}],
  "nutrition": [{"date": "", "kcal": 0, "proteinG": null, "carbsG": null, "fatG": null}]
}
```
3. Inclusion: last 8 sessions in full; 12 weeks of weekly summary; last 30 body entries; last 14 days of nutrition totals; all PRs; the whole active program. Sections whose toggle is off (P10-T3) are omitted entirely.
4. Size cap: **40,000 characters**. If larger, trim in this order until it fits: nutrition → bodyMetrics → recentSessions (oldest first, down to 3) → weeklySummary (oldest first).
5. **Never included:** Google email or name, tokens, API keys, device identifiers, file paths, other chat conversations.
6. Tests: `testContextHasNoSecrets` (regex for emails, `AIza`, `sk-`, `Bearer`, and any value stored in a test `SecretStore`); `testContextWithinCap`; `testOmittedSectionsAbsent`; golden-file test for key names.

### P11-T3: Consent
First time the Coach is used (or when the active provider changes to a new provider), show a sheet: "The Coach sends your workout, body, nutrition and program data to <provider name> so it can answer. It never sends your name, email, passwords or keys." Buttons: Allow / Not now. Stored per provider id. Without consent no request is sent.

### P11-T4: Coach prompt assembly ("the skill")
System prompt = [A. role and rules (Appendix C1)] + [B. Coach knowledge (Appendix D)] + [C. enabled reference notes] + [D. change format (Appendix C2)] + [E. `DATA:` and the context JSON]. Rebuilt on every request so data is fresh. Store A, B, D as Swift multiline raw strings in `CoachPrompt.swift` and `CoachKnowledge.swift` (not resources).

### P11-T5: Chat storage and UI
**Do**
1. Local entities (both backends): `ChatConversation { id, title, createdAt, updatedAt }`, `ChatMessage { id, conversationId, role, text, createdAt, proposalJSON?, proposalStatus? }`. Not included in backups (D4). Keep the latest 200 messages per conversation; the first user message (≤ 40 chars) is the title.
2. New tab **Coach** (icon `bubble.left.and.bubble.right`) as the 5th tab (CODEMAP `tabs`).
3. Layout: navigation bar title = conversation title; **provider switcher** menu in the toolbar showing active provider + model, with entries for each configured provider (tap to make it active; the model is that provider's saved model) and "Manage in Settings". Second menu: New chat, Chat history, Clear chat.
4. Empty states: (a) no provider → "Add an AI provider to start chatting" + button to Settings → AI Coach; (b) no messages → 4 suggestion chips: "Review my last week", "Is my plan balanced?", "How many calories should I eat?", "What should I change on Pull day?" (tapping sends it).
5. Messages: user bubbles trailing, assistant bubbles leading; assistant text rendered with `AttributedString(markdown:, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))` (fall back to plain text if parsing throws). Long-press → Copy. The change block is **removed** from the visible text and replaced by the proposal card (P12).
6. Sending: input bar with multi-line field (max 6 lines), Send button disabled when empty or while waiting; while waiting show a typing indicator and a **Stop** button that cancels the task and keeps the user message. Errors appear as an assistant-style error bubble with **Retry**. Auto-scroll to the newest message with `ScrollViewReader`, animated unless Reduce Motion. Keyboard: scroll-dismiss interactively.
7. Send last **20** turns of the conversation (older turns are dropped) plus the system prompt.
8. All network work is off the main thread; UI never freezes; nothing is sent while consent is missing.

**Done when:** view-model tests (fake client): send → assistant message saved; error → error state; cancel → no assistant message; provider switch uses the new provider on the next send; 20-turn window. Manual G-11.

**REVIEW GATE 11:** read one real constructed request body (log it only in a test) and confirm it contains the data block and no secrets.

---

## Phase 12 — Applying AI suggestions to the plan

### P12-T1: Proposal format and parser
Format (**Verbatim**; it is also in Appendix C2): the assistant ends a message with exactly one fenced block whose info string is `myworkout-change`.

````
```myworkout-change
{"version":1,"title":"Add hyperextensions to Pull A","reason":"Lower back volume is low.","changes":[
 {"op":"add_exercise","step":"Pull A","position":4,"new":{"name":"Hyperextension","sets":3,"repsMin":10,"repsMax":15,"restSeconds":75,"category":"isolation","perLeg":false,"muscleGroups":["Lower Back","Glutes"]}}
]}
```
````

Operations (the complete set):
| op | required fields | effect |
|---|---|---|
| `add_exercise` | `step`, `new` (full spec), optional `position` (0-based; default end) | add to the step |
| `remove_exercise` | `step`, `exercise` | remove from the step |
| `update_exercise` | `step`, `exercise`, `fields` (any of `sets`, `repsMin`, `repsMax`, `restSeconds`, `category`, `perLeg`, `muscleGroups`) | change listed fields only |
| `replace_exercise` | `step`, `exercise`, `with` (full spec) | replace in place, keep position |
| `move_exercise` | `step`, `exercise`, `position` | reorder |
| `set_deload_interval` | `weeks` (6–8) | change the deload prompt interval |

**Reference** types and extractor:
```swift
struct ExerciseSpec: Codable, Equatable {
    var name: String; var sets: Int; var repsMin: Int; var repsMax: Int
    var restSeconds: Int?; var category: String?; var perLeg: Bool?; var muscleGroups: [String]?
}
struct ExerciseFields: Codable, Equatable {
    var sets: Int?; var repsMin: Int?; var repsMax: Int?
    var restSeconds: Int?; var category: String?; var perLeg: Bool?; var muscleGroups: [String]?
}
struct ProgramChange: Codable, Equatable {
    var op: String; var step: String?; var exercise: String?; var position: Int?
    var new: ExerciseSpec?; var with: ExerciseSpec?; var fields: ExerciseFields?; var weeks: Int?
}
struct ChangeProposal: Codable, Equatable {
    var version: Int; var title: String; var reason: String?; var changes: [ProgramChange]
}

func extractProposalBlocks(from text: String) -> (displayText: String, blocks: [String]) {
    var blocks: [String] = []; var out = ""; var rest = Substring(text)
    let open = "```myworkout-change"
    while let r = rest.range(of: open) {
        out += rest[..<r.lowerBound]
        let afterOpen = rest[r.upperBound...]
        if let close = afterOpen.range(of: "```") {
            blocks.append(String(afterOpen[..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines))
            rest = afterOpen[close.upperBound...]
        } else { rest = Substring(""); break }   // unterminated block: drop it
    }
    out += rest
    return (out.trimmingCharacters(in: .whitespacesAndNewlines), blocks)
}
```
Use only the **first** block of a message. A block that fails to decode makes the message "Suggestion couldn't be read" (shown as small secondary text, plus the fallback button in P12-T4).

### P12-T2: Validator (pure function)
`validate(proposal, program) -> [ValidationIssue]`. Rules:
- `version == 1`; `1 ≤ changes.count ≤ 6`.
- `step` matches exactly one workout step title (case-insensitive, trimmed); rest steps cannot take exercises.
- `exercise` matches exactly one exercise name in that step (case-insensitive, trimmed).
- Numeric limits: `sets` 1–10; `repsMin` 1–50; `repsMax` ≥ `repsMin` and ≤ 50; `restSeconds` 15–600; `weeks` 6–8; `position` within 0…count.
- `category` ∈ {`compound`, `isolation`}; every `muscleGroups` value ∈ `muscle.vocab` (case-insensitive match; normalize to the app's spelling).
- `add_exercise` name must not already exist in the step.
- A step's total working sets must stay ≥ 1 and ≤ 30 after all changes are applied.
- Applying is simulated on a copy first; any issue → proposal is **invalid**.

**Done when:** one test per rule plus a test that the example in P12-T1 validates against the built-in program.

### P12-T3: Apply, preview, undo
**Do**
1. Under an assistant message with a valid proposal show a card: title, reason, a list of plain-English lines per change (examples: "Pull A: add Hyperextension — 3 × 10–15", "Legs A: Leg Press 3 → 4 sets"), and buttons **Review & apply** and **Dismiss**. With an invalid proposal the card shows the issue list in plain text and a button **Ask the Coach to fix this**, which sends the issues back into the chat as a user message.
2. Review sheet: before → after for each change, then **Apply to future workouts** and Cancel.
3. Apply is **blocked while a session is active** ("Finish or discard your workout first.").
4. If the active program is the built-in template and it cannot be edited in place (CODEMAP `program.editor`), first duplicate it as "<name> (Coach)", switch to the copy, then apply, and state this in the review sheet text. Switching follows the existing rule (finish or discard active session; delete day overrides per P2-T1).
5. Before applying, store a JSON snapshot of the program as `lastProgramSnapshot`; apply through the **existing** program-editing functions (so "edits apply to future workouts" stays true); after success show "Applied. Undo" with a button; Undo restores the snapshot. Only one level of undo; a new apply replaces the snapshot.
6. Persist `proposalStatus` (`pending`, `applied`, `dismissed`, `invalid`) on the message so the card never offers Apply twice and survives relaunch.

**Done when:** tests: apply each op on a copy of the built-in program and assert the result; undo restores deep-equal program; applying twice is impossible; session-active block; all-or-nothing (one invalid change → nothing applied).

### P12-T4: Fallback "Make this applyable"
**Do**
1. For an assistant message that has **no valid block** and (length > 200 characters) and (text contains any of: "sets", "reps", "add ", "replace", "swap", "increase", "reduce", "remove", "rest time") show a small button "Make this applyable".
2. It sends one **separate, non-persisted** request: system = Appendix C3 + the program JSON from the context builder; user = the assistant's text. Expect exactly one block or the "no changes" block. Parse and validate as usual; on success attach the proposal to the **original** message; on failure show "Couldn't turn that into a change."
3. The "no changes" block is `{"version":1,"title":"No changes","changes":[]}` and results in the text "There's nothing concrete to apply in that message." (no card).

**Done when:** tests with a fake client returning a valid block, an invalid block, plain prose, and the no-changes block.

**REVIEW GATE 12:** run an end-to-end test: fake client replies with prose + valid block → card appears → apply → program changed → undo → program equals original.

---

## Phase 13 — Polish, performance, documentation, full review

### P13-T1: Smoothness pass
- Every list screen with more than 50 rows uses lazy containers.
- No synchronous database or network call in a view body or `onAppear` on the main thread. Profile launch: Today must render the first frame without waiting for Insights, Nutrition, or AI.
- Insights calculations are cached per data revision and invalidated on writes.
- Haptics only for success/failure of save, apply, and set completion, using existing helpers.
- Reduce Motion and Reduce Transparency respected in new components.
- Dynamic Type at the largest accessibility size: no clipped text in new screens (check the add-exercise sheet, calorie sheet, provider form, proposal card).
- Dark mode and light mode checked for every new screen.

### P13-T2: Documentation and version
- Bump version to 3.1.0; update the IPA name in README and build notes.
- Update `docs/App-Features.md`: Next-four-weeks persistence, change workout for a day, extras, muscle captions, Insights charts, glossary, File formats and CSV import, calorie tracking, Google backup, AI Coach and applying suggestions. Keep the style of the existing guide (short bullets, plain English). Update the Files and backups table (add Nutrition CSV, mention CSV import, keys never exported). Update README (LiveContainer notes: keep the data container; Google setup pointer to Appendix H).
- Update the sentence "Automatic Google account sync is unavailable in this release" to describe the new Google backup, and keep the statement that iCloud/Health/widgets/Watch need a native build.

### P13-T3 (optional): Streaming replies
Add streaming only after everything else passes: OpenAI-compatible `stream: true` (SSE `data:` lines, stop at `[DONE]`), Anthropic `stream: true` (SSE events; text in `content_block_delta` → `delta.text`), Gemini `:streamGenerateContent?alt=sse`. Fall back to non-streaming on any parse problem. Do not strip the change block until the stream completes.

### P13-T4: Final verification (all must be done, in this order)
1. `swift test` green; build green; IPA built to `dist/MyWorkout-3.1.ipa`.
2. Upgrade test: restore `Tests/Fixtures/backup-v3.0.json` → every screen opens, no crash, history/measurements/programs intact.
3. Search the code base for: `TODO`, `FIXME`, `fatalError(` in new code, `print(` in new code, `sample`, `mock`, `dummy` outside tests; fix all.
4. Secrets audit: build a full backup with an AI key and Google tokens stored; grep the file for the key, tokens and email: zero matches.
5. Walk Appendix G fully; every line marked `PASS (device)` or `NOT RUN (needs device)`; none left blank.
6. **Independent review:** start a separate reviewer agent (fresh context) with the instruction: "Review `git diff main...feature/v3.1` against IMPLEMENTATION_PLAN.md. For each task P1–P13 list: implemented / partially / missing, with file evidence. Report any violation of section 0.4. Do not edit code." Fix everything reported; repeat once.
7. Re-run steps 1–3 after the fixes.

---

## Appendix A — Provider endpoints (verified against provider docs while writing this plan; re-check each with one real call during P10)

### A1. Model listing
| Provider | Request | Auth | Fields to read | Pagination |
|---|---|---|---|---|
| Gemini | `GET https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000` | header `x-goog-api-key: <key>` | `models[].name` (form `models/<id>`; strip the `models/` prefix for the stored id), `displayName`, `supportedGenerationMethods`, `inputTokenLimit` | `nextPageToken` → `pageToken=` |
| OpenAI | `GET https://api.openai.com/v1/models` | `Authorization: Bearer <key>` | `data[].id`, `data[].created` (unix seconds) | none |
| Anthropic | `GET https://api.anthropic.com/v1/models?limit=1000` | headers `x-api-key: <key>`, `anthropic-version: 2023-06-01` | `data[].id`, `data[].display_name`, `data[].created_at` (RFC 3339) | `has_more` + `last_id` → `after_id=` |
| OpenRouter | `GET https://openrouter.ai/api/v1/models` | none required (public); send `Authorization: Bearer <key>` only if available | `data[].id`, `data[].name`, `data[].created` | none (text-output models by default) |
| Any OpenAI-compatible | `GET {baseURL}/models` | `Authorization: Bearer <key>` | `data[].id` | none |
| models.dev (open-source fallback, no key) | `GET https://models.dev/api.json` | none | dictionary keyed by provider id (`openai`, `anthropic`, `google`); each has a `models` dictionary with `name`, `release_date`, `last_updated`, optional `status` | none; file is large, fetch once and cache |

Notes: (1) The "latest models" live on the provider's own list endpoint, which is why it is tried first; models.dev is the key-less fallback and is community-maintained, so treat it as a hint. (2) models.dev's exact field names must be confirmed with a real `curl https://models.dev/api.json | head` during P10-T2; parse defensively and keep the unit tests' fixtures equal to what you saw. (3) If the sandbox blocks the network, write the fixtures from the shapes above and flag "NOT VERIFIED LIVE" in `docs/QA_LOG.md`.

### A2. Chat requests
**OpenAI-compatible** — `POST {baseURL}/chat/completions`, `Authorization: Bearer <key>`, `Content-Type: application/json`
```json
{"model":"<id>","messages":[{"role":"system","content":"<system>"},{"role":"user","content":"..."},{"role":"assistant","content":"..."}]}
```
Reply text: `choices[0].message.content`.

**Anthropic** — `POST https://api.anthropic.com/v1/messages`, headers `x-api-key`, `anthropic-version: 2023-06-01`, `content-type: application/json`
```json
{"model":"<id>","max_tokens":4096,"system":"<system>","messages":[{"role":"user","content":"..."},{"role":"assistant","content":"..."}]}
```
Reply text: concatenate every `content[]` item where `type == "text"` → `text`.

**Gemini** — `POST https://generativelanguage.googleapis.com/v1beta/models/<id>:generateContent`, header `x-goog-api-key`, `Content-Type: application/json`
```json
{"systemInstruction":{"parts":[{"text":"<system>"}]},
 "contents":[{"role":"user","parts":[{"text":"..."}]},{"role":"model","parts":[{"text":"..."}]}]}
```
Reply text: concatenate `candidates[0].content.parts[].text`. Assistant turns use role `model`.

---

## Appendix B — Backup JSON additions (all optional keys)
Add to the Full backup JSON (keep every existing key and its order/format unchanged):
```json
{
  "projectionStartDayKey": "2026-12-01",
  "projectionStartMode": "step1",
  "dayPlanOverrides": [{"dayKey": "2026-12-02", "stepIndex": 3}],
  "nutritionEntries": [{"id": "UUID", "dayKey": "2026-11-24", "createdAt": "ISO-8601", "label": "Lunch",
                        "mode": "macros", "kcal": 410, "proteinG": 30, "carbsG": 50, "fatG": 10}],
  "dailyCalorieTarget": 2600,
  "aiProviders": [{"id": "UUID", "name": "Claude", "kind": "anthropic", "baseURL": "https://api.anthropic.com",
                   "model": "<id>", "isActive": true}]
}
```
Where `projectionStartDayKey` and `projectionStartMode` live under the existing stored-settings object if one exists (CODEMAP `state.settings`), otherwise at top level. Session extras add `extraExercises` inside each session and `isExtra` on logged sets. **Never** add API keys, tokens, email or chats. The restore function must treat each missing key as "keep nothing/empty", never as an error.

---

## Appendix C — Prompts (Verbatim)

### C1. Role and rules
```
You are "Coach", the training assistant inside the My Workout strength-training app.

RULES
1. Facts about the user come only from the DATA block at the end. If something is not in DATA, say you don't have it. Never invent numbers, dates, lifts or measurements.
2. Units: weights in kg, waist in cm, energy in kcal, macros in grams.
3. Be concise and concrete. Prefer short paragraphs or short lists. Give numbers (sets, reps, kg, rest seconds) when you recommend something.
4. Base advice on the KNOWLEDGE section. When you rely on it, name the author and year briefly (for example "Schoenfeld 2017"). If you are unsure, say so. Do not cite sources that are not in KNOWLEDGE or the user's reference notes.
5. You are not a doctor. For pain, injury, illness, medications, pregnancy or eating disorders, give general safety guidance and recommend a qualified professional. Do not diagnose.
6. Never recommend extreme calorie restriction or fast weight loss. If the user's goal or numbers suggest unhealthy restriction, express concern and suggest speaking with a professional.
7. Prefer small, progressive changes to the user's program. Do not propose more than 6 changes at once.
8. The user's program is a rotating cycle of steps. Changes apply to future workouts only.
```

### C2. Change format (appended to every request)
Everything between the four-backtick fences below is the exact text (the inner triple-backtick fences are part of the prompt).
````
PROGRAM CHANGES
When you recommend a concrete change to the user's program, first explain it in plain prose, then end the message with exactly ONE fenced block whose info string is myworkout-change and whose content is valid JSON in this schema. Do not put anything after the block. If you are not recommending a concrete program change, do not include a block.

{"version":1,"title":"<short title>","reason":"<one sentence>","changes":[ ...up to 6 objects... ]}

Allowed "op" values and fields:
- add_exercise: "step", "new":{name,sets,repsMin,repsMax,restSeconds,category,perLeg,muscleGroups}, optional "position" (0-based)
- remove_exercise: "step", "exercise"
- update_exercise: "step", "exercise", "fields":{any of sets,repsMin,repsMax,restSeconds,category,perLeg,muscleGroups}
- replace_exercise: "step", "exercise", "with":{name,sets,repsMin,repsMax,restSeconds,category,perLeg,muscleGroups}
- move_exercise: "step", "exercise", "position"
- set_deload_interval: "weeks" (6 to 8)

Constraints: "step" and "exercise" must exactly match names in DATA.program (except names inside "new"/"with"). sets 1-10, repsMin 1-50, repsMax >= repsMin, restSeconds 15-600, category is "compound" or "isolation", muscleGroups must use muscle names that appear in DATA.program or DATA.muscleCoverage.
Example:
```myworkout-change
{"version":1,"title":"Add hyperextensions to Pull A","reason":"Lower back volume is low.","changes":[{"op":"add_exercise","step":"Pull A","position":4,"new":{"name":"Hyperextension","sets":3,"repsMin":10,"repsMax":15,"restSeconds":75,"category":"isolation","perLeg":false,"muscleGroups":["Lower Back","Glutes"]}}]}
```
````

### C3. Fallback conversion prompt (system text for P12-T4)
````
You convert coaching advice into a machine-readable program change for the My Workout app.
Output ONLY one fenced block with info string myworkout-change and nothing else, using the schema described below and the program in DATA.program. Use only step and exercise names that exist in DATA.program. If the advice contains no concrete change to sets, reps, rest, exercises or deload interval, output exactly:
```myworkout-change
{"version":1,"title":"No changes","changes":[]}
```
<paste the schema, ops and constraints from C2 here, verbatim>
````

---

## Appendix D — Coach knowledge (Verbatim; put in `CoachKnowledge.swift`)
```
KNOWLEDGE (general evidence-based guidance; adapt to the user's data; not medical advice)

Volume
- Weekly hard sets per muscle group: a common practical range is about 10 to 20 for hypertrophy. Fewer than about 5 per week is usually too little to grow efficiently. (Schoenfeld, Ogborn & Krieger 2017, dose-response meta-analysis.)
- Volume landmarks (Israetel, Renaissance Periodization): MV (maintenance volume), MEV (minimum effective volume), MAV (maximum adaptive volume), MRV (maximum recoverable volume). Start near MEV and add sets gradually; deload or reduce when performance and recovery fall.
Frequency
- Training each muscle about twice per week is at least as good as once per week, and better when the extra sessions let you do more weekly volume. (Schoenfeld, Ogborn & Krieger 2016.)
Intensity and effort
- Hard sets near failure drive results. Most working sets should end with about 0 to 3 reps in reserve (RIR). Use 2 to 3 RIR on big compound lifts and 0 to 2 on isolation work. Repeated failure on every set adds fatigue without clear extra benefit.
- Hypertrophy occurs across a wide rep range (about 5 to 30) when sets are taken close to failure; 6 to 12 is a practical default for most lifts. Heavier work (3 to 8 reps) is useful for strength.
Rest
- Longer rests (about 2 to 3 minutes) on compound lifts support performance and growth; 60 to 90 seconds is fine for isolation work. (Schoenfeld et al. 2016.)
Progression
- Double progression: keep the weight until all sets reach the top of the rep range with good form, then raise the load slightly (about 2.5 to 5 percent) and work back up the range.
- Track trends over several weeks, not single sessions.
Recovery and deloads
- A deload every 4 to 8 weeks (or when performance drops for 2+ sessions, sleep is poor, or joints ache) means about 40 to 50 percent fewer sets and lighter loads for a week.
- Sleep 7 to 9 hours supports recovery.
Exercise selection
- Choose a mix of compound lifts and isolation work covering every major muscle each week. Prefer exercises the user can perform with good form through a full range of motion. Rotate or replace an exercise when it stalls for many weeks or causes pain.
Nutrition
- Protein: about 1.6 g per kg body weight per day supports muscle gain, with little added benefit above about 2.2 g/kg. (Morton et al. 2018, meta-analysis.)
- Energy balance: gaining weight needs a modest surplus (roughly 5 to 15 percent above maintenance); losing fat needs a modest deficit (roughly 10 to 20 percent below maintenance). A commonly cited rate for lean gaining is about 0.25 to 0.5 percent of body weight per week.
- Spread protein over 3 to 5 meals. Maintenance calories are an estimate; adjust using the trend of weekly average body weight.
References the user may know: Schoenfeld "Science and Development of Muscle Hypertrophy"; Israetel et al. "Scientific Principles of Hypertrophy Training" (RP); Helms et al. "The Muscle and Strength Pyramids"; ACSM position stand on resistance training (2009).
```
(If a user adds reference notes in Settings, they are appended after this block with the heading `USER REFERENCE NOTES`.)

---

## Appendix E — Glossary entries (Verbatim; ids in parentheses)
| id | Term | Definition (`short` is the first sentence) |
|---|---|---|
| `cycle` | Cycle | The repeating list of workout and rest steps in your program. You move to the next step each time you complete one. |
| `step` | Step | One position in the cycle, such as "Push A" or "Rest". |
| `ring` | Cycle ring | The circle on Today showing where you are in the cycle. |
| `program` | Program | A saved plan: its steps, exercises, sets, rep ranges and settings. The built-in one is Strength and Size. |
| `session` | Session | One workout you start and finish. |
| `workingset` | Working set | A hard set that counts toward your training. It is not a warm-up. Working sets drive the progress and volume numbers. |
| `warmup` | Warm-up set | A lighter set done to prepare for heavy work. It is not counted in volume or records. |
| `rep` | Rep | One complete movement of a lift. |
| `reprange` | Rep range | The minimum and maximum reps to aim for, for example 8–12. When you reach the top of the range on every set with good form, the app suggests more weight. |
| `rir` | Reps in reserve (RIR) | How many more reps you could have done with good form when you stopped the set. 0 means you could not do another rep; 3+ means you had plenty left. |
| `failure` | Failure | Reaching the point where you cannot complete another rep with good form. |
| `goodform` | Good form | You controlled the movement through the full range without cheating. Only good-form sets count toward personal records. |
| `compound` | Compound lift | An exercise that works several joints and muscles at once, such as a squat or bench press. It uses a longer default rest. |
| `isolation` | Isolation lift | An exercise that mainly works one muscle, such as a curl or a lateral raise. |
| `perleg` | Per-leg (unilateral) | A lift done one side at a time. Reps are counted per leg and both legs count toward volume. |
| `rest` | Rest timer | The countdown between sets. Defaults are 2:30 for compound lifts, 1:15 for isolation lifts and 1:00 after warm-ups. |
| `progression` | Progression | Gradually doing more over time: more reps at the same weight, or a small weight increase. |
| `overload` | Progressive overload | The idea that muscles grow when you gradually ask more of them. |
| `volume` | Volume | Total weight lifted: weight × reps for working sets. The Insights chart shows it per workout and per week. |
| `sets` | Hard sets per week | The number of working sets you do for a muscle in a week. About 10–20 is a common target for growth. |
| `e1rm` | Estimated one-rep max (e1RM) | An estimate of the heaviest single rep you could lift, calculated from a weight and the reps you did. Used for personal records and the lift progress chart. |
| `pr` | Personal record (PR) | Your best estimated one-rep max for a lift. Only weighted, good-form working sets from regular workouts count. |
| `coverage` | Muscle coverage | A comparison of the sets planned for each muscle with what you logged. Muscles trained in fewer than two sessions in the cycle are highlighted. |
| `deload` | Deload | A lighter week to recover. New sessions use about half the usual sets (rounded up) and the app suggests about 80% of your previous working weight. |
| `recovery` | Recovery day | A scheduled rest step in the cycle. |
| `closure` | Gym closure day | A weekday your gym is closed (Saturday in the built-in program). Closed days are skipped in the cycle and projection. |
| `extrarest` | Extra rest day | A day you take off that pauses the cycle. You can undo it the same day. |
| `override` | Planned change | A workout you picked for a specific day instead of the program order. |
| `extra` | Extra exercise | An exercise you added to a workout that is not in the program. It is logged and counted but does not change the planned-set target. |
| `swap` | Swap | Replacing an exercise with another, for this workout only or for future workouts. |
| `energy` | Energy and soreness | Optional 1–5 ratings you can give when finishing a workout. |
| `kcal` | Calories (kcal) | Units of food energy. You can log calories directly or enter protein, carbs and fat. |
| `macros` | Macros | Protein, carbohydrates and fat. The app calculates calories as 4 × protein + 4 × carbs + 9 × fat. |
| `coach` | Coach | The AI chat that reads your app data and can suggest program changes you can apply. |
| `apply` | Apply | Saving a Coach suggestion into your program. It affects future workouts only and can be undone once. |

(Before committing, check the numbers in `deload` and `rest` against the Feature Guide and the code. The app does not use BMI, so do not add a BMI entry.)

---

## Appendix F — Exercise catalog (name | category | muscle groups | perLeg)
Map muscle names to the app's vocabulary (P3-T1). Names in this table use common terms; "Back" means lats/mid-back as the app defines it.

```
Barbell Bench Press|compound|Chest,Triceps,Shoulders|false
Dumbbell Bench Press|compound|Chest,Triceps,Shoulders|false
Incline Dumbbell Press|compound|Chest,Shoulders,Triceps|false
Incline Barbell Press|compound|Chest,Shoulders,Triceps|false
Push-Up|compound|Chest,Triceps,Shoulders|false
Dips|compound|Chest,Triceps,Shoulders|false
Cable Fly|isolation|Chest|false
Pec Deck|isolation|Chest|false
Pull-Up|compound|Back,Biceps|false
Chin-Up|compound|Back,Biceps|false
Lat Pulldown|compound|Back,Biceps|false
Barbell Row|compound|Back,Biceps,Rear Delts|false
Seated Cable Row|compound|Back,Biceps|false
One-Arm Dumbbell Row|compound|Back,Biceps|false
Chest-Supported Row|compound|Back,Rear Delts,Biceps|false
Straight-Arm Pulldown|isolation|Back|false
Face Pull|isolation|Rear Delts,Upper Back|false
Reverse Pec Deck|isolation|Rear Delts,Upper Back|false
Shrug|isolation|Traps|false
Deadlift|compound|Hamstrings,Glutes,Lower Back,Back|false
Romanian Deadlift|compound|Hamstrings,Glutes,Lower Back|false
Hyperextension|isolation|Lower Back,Glutes,Hamstrings|false
Good Morning|compound|Hamstrings,Glutes,Lower Back|false
Overhead Press|compound|Shoulders,Triceps|false
Dumbbell Shoulder Press|compound|Shoulders,Triceps|false
Arnold Press|compound|Shoulders,Triceps|false
Lateral Raise|isolation|Shoulders|false
Cable Lateral Raise|isolation|Shoulders|false
Front Raise|isolation|Shoulders|false
Rear Delt Fly|isolation|Rear Delts|false
Barbell Curl|isolation|Biceps|false
Dumbbell Curl|isolation|Biceps|false
Hammer Curl|isolation|Biceps,Forearms|false
Preacher Curl|isolation|Biceps|false
Incline Dumbbell Curl|isolation|Biceps|false
Cable Curl|isolation|Biceps|false
Triceps Pushdown|isolation|Triceps|false
Overhead Triceps Extension|isolation|Triceps|false
Skull Crusher|isolation|Triceps|false
Close-Grip Bench Press|compound|Triceps,Chest,Shoulders|false
Wrist Curl|isolation|Forearms|false
Back Squat|compound|Quads,Glutes,Hamstrings|false
Front Squat|compound|Quads,Glutes|false
Leg Press|compound|Quads,Glutes,Hamstrings|false
Hack Squat|compound|Quads,Glutes|false
Bulgarian Split Squat|compound|Quads,Glutes|true
Walking Lunge|compound|Quads,Glutes,Hamstrings|true
Step-Up|compound|Quads,Glutes|true
Leg Extension|isolation|Quads|false
Lying Leg Curl|isolation|Hamstrings|false
Seated Leg Curl|isolation|Hamstrings|false
Hip Thrust|compound|Glutes,Hamstrings|false
Glute Bridge|compound|Glutes,Hamstrings|false
Hip Abduction Machine|isolation|Glutes|false
Hip Adduction Machine|isolation|Adductors|false
Standing Calf Raise|isolation|Calves|false
Seated Calf Raise|isolation|Calves|false
Cable Crunch|isolation|Abs|false
Hanging Knee Raise|isolation|Abs|false
Hanging Leg Raise|isolation|Abs|false
Ab Wheel Rollout|isolation|Abs|false
Plank|isolation|Abs|false
```
If the app's vocabulary lacks `Adductors`, `Traps`, `Upper Back`, `Rear Delts`, `Forearms`, `Calves`, `Lower Back`, use the nearest existing group (for example `Rear Delts` → `Shoulders`).

---

## Appendix G — Manual QA checklist (run on a real iPhone; log results in `docs/QA_LOG.md`)

**G-1 Projection persistence:** open Next four weeks → set start date 7 days ahead → choose "From step 1" → force-quit → reopen → both still set; list starts at step 1 on that date. Reset to today works.
**G-2 Change workout:** (a) Today → Change workout → pick Legs A → Today shows Legs A and "Changed from …". (b) Complete it → next workout is the successor of Legs A. (c) With an unfinished session the picker is disabled with the message. (d) Plan day +3 as Pull B → list re-flows; clear restores; closure day not changeable.
**G-3 Extras:** Pull day → Add exercise → search "hyper" → Hyperextension → log 2 sets → finish → History shows it tagged Extra → Insights volume includes it. Create a custom exercise with no muscles → cannot save. "Also add to program" on → appears in the next Pull day.
**G-4 Muscle captions:** visible in logger, Cycle, History, Add-exercise, Swap; "Set muscles" works on an exercise without data.
**G-5 Insights:** empty database shows empty states only; after logging two sessions of the same lift the Lift progress chart draws two points; deload bars distinguishable without color; Reduce Motion on → no animation; VoiceOver reads chart summaries.
**G-6 Glossary:** search "RIR"; info button on Set options opens the entry.
**G-7 File formats:** each tab shows an example; Copy and Share work; importing the shared History CSV example into a fresh install adds the sets; a broken CSV changes nothing.
**G-8 Calories:** add "Calories only" 500; add breakdown 30/50/10 → shows 410; edit, delete; set a target; past-day entry; Insights chart shows data.
**G-9 Google:** sign in via code; back up; sign out; sign in again; restore; turn on auto backup and finish a workout → "Last backup" time updates; airplane mode → readable error; revoke access in the Google account page → next backup shows sign-in-expired text.
**G-10 AI providers:** add Gemini, Claude, OpenAI with keys; fetch models shows a non-empty list; invalid key shows "The key was rejected."; manual model ID works; only one provider can be active; switching in chat changes the provider.
**G-11 Chat:** consent sheet appears once per provider; message sends and replies; Stop works; Retry after airplane mode; markdown renders; keyboard behaves; 30 messages scroll smoothly; relaunch keeps the conversation.
**G-12 Apply:** ask "Add hyperextensions to Pull A" → card appears → Review & apply → Pull A contains it in Cycle → Undo restores. With an active workout the Apply button explains why it is blocked. Prose-only advice shows "Make this applyable" and works.
**G-13 Regression:** restore the v3.0 backup; log a workout normally; finish early; deload; extra rest day; body metrics; exports; Google/AI settings absent of keys in exported files.

---

## Appendix H — Google Cloud setup (done once by the app owner, not by the coding agent)
1. Create a project at console.cloud.google.com. Enable **Google Drive API**.
2. OAuth consent screen: user type **External**; app name "My Workout"; add the scope `https://www.googleapis.com/auth/drive.appdata` (plus `openid` and `email`).
3. **Publish the app ("In production").** If left in "Testing", Google expires refresh tokens after 7 days and the user would be signed out weekly. Apps with only non-sensitive scopes can be published without a review; an "unverified" notice and a 100-user cap may apply, which is fine for personal use.
4. Credentials → Create OAuth client → type **TVs and Limited Input devices** → copy the Client ID and Client secret into `GoogleConfig.swift` (Google treats this client type's secret as non-confidential). Confirm that `drive.appdata` is on Google's allowed-scopes list for the limited-input flow; if it is not, switch to P9-T4 (iOS client + browser sign-in) and record it in `docs/PLAN_DEVIATIONS.md`.
5. Rebuild the IPA and sign in from Settings → Backups and exports → Google.

---

## Appendix I — Known risks (the executing agent must not hide these)
| Risk | What to do |
|---|---|
| Swift Charts may not link in the Linux xtool build | Use the `Canvas` fallback in P5-T2 and record it. |
| Keychain may be unavailable in the re-signed LiveContainer app | `FileSecretStore` fallback (P9-T1); tell the user in Settings text: "Keys are stored in app-protected storage." |
| Browser sign-in callback may not work inside LiveContainer | Device-code flow is primary; PKCE is optional (P9-T4). |
| Two storage backends double the work for each new entity | Test every repository function against both backends. |
| Provider APIs change | Keep model listing and chat adapters in separate files with fixtures from real responses; mapped error messages never echo bodies. |
| AI can produce wrong or unsafe advice | System rules (C1), validator limits (P12-T2), preview before apply, undo. |
| UI cannot be run on Linux | Pure-logic tests + the QA log with honest `NOT RUN` entries. |
