# Plate Logic Implementation Handoff

**Purpose:** Complete the UI/UX overhaul and technical remediation from the dual-agent design critique and native audit of MyWorkout.

**Current date:** 2026-12-22 (implementation status updated 2026-12-23)
**Audit result:** Design Health **28/40 (Good)**, Native Audit **13/20 (Acceptable)**.
**Persisted critique snapshot:** `.impeccable/critique/2026-12-22T05-33-23Z__sources-myworkout.md`
**Review evidence:** Source-only SwiftUI review (Linux host; no iOS Simulator/device). No app code was changed during the critique/audit run.

---

## 1. Design Images (stable paths in repo)

All mockups are rendered concept screens, not implemented app screens. They are copied here so another agent can open them:

- **Today:** `Design/Mockups/PlateLogic/01-today.png`
- **Active logger:** `Design/Mockups/PlateLogic/02-logger.png`
- **Progress:** `Design/Mockups/PlateLogic/03-progress.png`
- **Coach:** `Design/Mockups/PlateLogic/04-coach.png`
- **Rendering helper:** `Design/Mockups/PlateLogic/render_mockups.py` (Pillow concept renderer; uses Inter as an SF Pro stand-in. Implementation target is SF Pro + SF Mono.)
- Original temporary copies also exist at `/tmp/opencode/gym-mockups/` while this machine survives.

### Design direction: “Plate Logic”

- Palette derived from the existing app icon (`Resources/AppIcon.png`):
  - Midnight navy: `#17213B` (primary hero, primary text)
  - Chalk: `#F4EFE7` (page background)
  - Surface: `#FFFDF9` (cards)
  - Peach: `#FFB6A0` (primary CTA fill, progress highlight)
  - Peach soft: `#FFE1D6` (selected rows, info strips)
  - Burnt coral: `#A94729` (text-only accent/links on light)
  - Success: `#2D6B58`
  - Muted text: `#5E6578`
  - Hairline: `#DED6CA` / soft `#EAE3D8`
- Contrast (computed): navy on chalk 13.93:1; navy on surface 15.69:1; muted on chalk 5.08:1; navy on peach 9.45:1; burnt on surface 5.71:1.
- **Type:** System UI font SF Pro via text styles; SF Mono (or `.monospacedDigit()` / `.monospaced`) for load/reps/data. Retire Roboto as the global UI face; do not ship unused `Inter.ttf`.
- **Signature element:** barbell-plate motif from the app icon encodes session/set progress. Use it sparingly in Today hero, logger set progress, and Progress hero.
- **Structure:** one primary action per screen; thumb-zone primary CTA in logger; previous set + suggestion visible beside weight/reps; no dashboard pile on Today; structured reviewable Coach proposal cards.

---

## 2. Hard Constraints / Workspace Warnings

1. **Do not revert or clean pre-existing working-tree changes.** `git status` is heavily dirty:
   - Many pre-existing modified Swift/Core/tests files.
   - `docs/*` files are deleted in the working tree; do not restore or delete more without explicit owner request.
   - `.design-rules` and `.gitmodules` are staged.
2. Prior dispatch work is partially applied:
   - `f3-coach-presets` completed and was verified (5 filtered tests, 229 full tests).
   - `f1-progression-ai` and `f2-coach-schedule` dispatches ended on a provider limit; their reports are empty/partial (`f1` empty, `f2` 11 lines). Their edits may be incomplete/unverified. Do not assume complete; inspect and test before building on them.
   - Reports live under `.dispatch/2026-12-21-gym-ai-actions/`.
3. Do not overwrite unrelated changes in `CoachView.swift`, `WorkoutStyle.swift`, `WorkoutHome.swift`, `WorkoutLogger.swift`, tests, or docs. Make targeted edits and verify diffs.
4. This Linux host has **no iOS Simulator/device**: iOS-guarded SwiftUI code cannot be runtime-tested here. Use `swiftc -parse` for syntax; use `swift test` for cross-platform `WorkoutCore` behavior. If a macOS/Xcode environment is available, also build and run on Simulator/device.
5. Update the existing `WorkoutStyle.swift` / `WorkoutDesign.swift` carefully: many screens depend on `Palette`, `Page`, `PrimaryButton`, `OutlineAction`, `WorkoutSettingsGroup`, and `WorkoutDesign.font`.
6. .design-rules project rule: load relevant `.design-rules/references/hig/*.md` before giving further design feedback (already loaded in the audit; keep any new HIG citations honest).

---

## 3. Ordered Implementation Plan

### Phase 0 — Baseline & unblock partial work

- [x] Inspect `git status --short` and `git diff --stat`; identify pre-existing vs partial `f1`/`f2` edits.
- [x] Run baseline tests before edits (parse, `swift test`; `scripts/check.sh` not run because no iOS SDK):
  - `swiftc -parse` on touched files.
  - `swift test --build-system native --scratch-path /tmp/gym-baseline-tests`
  - If present/needed: `scripts/check.sh` (read it first; it runs Swift/Python tests, iOS builds, contrast, secrets; may require tools not present on this host).
- [x] Verified added f1/f2/f3 domain behavior through the full test suite (283 tests green). Earlier dispatch reports remain partial; no unrelated edits were discarded.

### Phase 1 — P0 recovery fix

**P0: Generic global error alert strands users**

- File: `Sources/MyWorkout/MyWorkoutApp.swift` (current generic alert `MyWorkoutApp.swift:363-370`; rest-alert permission message around line 301; refresh/task around `147-162`).
- Problem: `.alert("Couldn’t complete action", ...)` gives raw error text and only `Done`.
- Change:
  - Add a typed/contextual error presentation model (title, message, optional primary recovery action such as `Open Settings`, `Retry`, `Review Data`, optional cancel) so feature-originating errors can offer recovery.
  - Keep `store.error` generic fallback only for truly unknown failures.
  - Route rest-alert permission denial to an alert with `Open Settings`; route backup/chat failures to retry/review where feasible.
  - Ensure local inline errors remain local (ActiveSetEditor, ProgramEditor, CoachView, FinishWorkoutSheet) and are not swallowed into the generic alert.
- Acceptance:
  - No alert has only an opaque message + `Done` for known recovery paths.
  - VoiceOver reads title, message, and recovery action clearly.
  - Parse + relevant tests pass.

### Phase 2 — Plate Logic design foundation & accessibility

**P1: Visual system forks; Increase Contrast/Bold Text do not propagate**

Primary files:
- `Sources/MyWorkout/WorkoutStyle.swift`
- `Sources/MyWorkout/WorkoutDesign.swift`
- `Sources/MyWorkout/MyWorkoutApp.swift`
- `Sources/MyWorkout/CycleViews.swift`
- Any custom buttons using `Palette.action`, `controlBorder`, `Palette.ink`, etc. Search:
  - `grep -RIn "Palette\\.action\\|Palette\\.accent\\|Palette\\.controlBorder\\|Palette\\.peach\\|Palette\\.lilac\\|colorSchemeContrast\\|legibilityWeight" Sources/MyWorkout`

Tasks:
- [x] Restored/retuned `Palette` to Plate Logic navy/chalk/peach with light, dark and Increase Contrast variants (`WorkoutStyle.swift`), preserving semantic token names:
  - Adaptive `paper`/`surface`/`ink`/`muted`/`rule`/`controlBorder`/`accent`/`danger`; use light/dark and increased-contrast variants.
  - Extend `Palette.adaptive` to resolve `UITraitCollection.accessibilityContrast` (or use asset catalogs in `Assets.xcassets` if preferred). Verify both appearances and increased contrast.
  - Collapse fixed `Palette.action`/`actionInk` into adaptive semantic accent roles; remove fixed `#004CFF` usage from buttons/message bubbles/selected states (or map it intentionally to adaptive accent).
  - Keep/chosen primary CTA color must pass contrast in both themes (navy on peach or follow semantic role; check every foreground/background pair).
- [x] Typography: system styles/SF Pro and monospaced digits; `Inter.ttf`/Roboto are outside the app target:
  - Use system text styles / SF Pro for body, labels, navigation, controls.
  - Use `.monospacedDigit()` or `.system(.body, design: .monospaced)` for weight/reps/data. Remove Roboto as global font if feasible; if retaining for a display moment, support `@Environment(\.legibilityWeight)` and remove from body/control text. Update `WorkoutDesign.font` callers accordingly.
  - Remove unused `Sources/MyWorkout/DesignAssets/Inter.ttf` (and unused license if no longer needed). Confirm `project.yml` resource copying/size.
- [x] Button system: peach capsule primary, outline secondary, destructive confirmations use role + outline danger styling; no duplicate primary on Today/Logger/Progress/Coach proposal:
  - Define clear roles: primary (filled), secondary (outline/tinted), tertiary/destructive. Limit to one primary action per view. Stop mixing `.borderedProminent` into custom surfaces where it creates competing primaries.
  - Destructive actions must not use filled primary styling (`CoachActionViews.swift:405-408` currently gives destructive actions `PrimaryButton` in `Palette.danger`). Use `.destructive`/role styling and clear confirmation.
- [x] Increase Contrast: `Palette.adaptive` resolves high-contrast values for all adaptive tokens, including text/borders/surfaces.
- [x] Verified no old blue palette values or raw hard-coded colors remain outside `WorkoutStyle` token definitions.
- [x] HIG references: `color.md › Best practices`, `typography.md › Using custom fonts`, `typography.md › Conveying hierarchy`, `accessibility.md › Vision`, `buttons.md › Role`.

### Phase 3 — P1 core flows: Today + active logger (Plate Logic)

Primary files:
- `Sources/MyWorkout/WorkoutHome.swift` (Today at ~`459-594`; tab shell ~`147-188`)
- `Sources/MyWorkout/WorkoutLogger.swift` (toolbar ~`380-443`; exercise card ~`485-514`; controls ~`674-762`; suggestion disclosure ~`811-895`; FinishWorkoutSheet ~`1044+`; rest timer ~`1112+`)
- `Sources/MyWorkout/WorkoutStyle.swift`
- `Sources/MyWorkout/SystemIntegration.swift` (QuickSetFeedbackInset)
- `Sources/MyWorkout/ActiveSetEditor.swift`, `WorkoutField.swift` as needed

Tasks:
- [x] **Today** redesigned toward `01-today.png` (source-verified; runtime visual QA pending):
  - Keep top-level Today/Program/History/Progress/Coach native `TabView` (5 tabs; fix icon consistency in Phase 6).
  - Header + date + profile action (48pt).
  - One dominant next-session hero card (navy; Plate Logic) with session name, focus or exercise preview, working sets count, barbell/plate progress motif, one peach `Start workout` / `Resume workout` / `View logged workout` primary action depending on state.
  - Move secondary modules (equipment chip, change workout, deload, weekly training, workload, nutrition, Coach CTA) out of the main vertical competing stack: compact contextual rows/sheets or conditionally shown only when relevant (e.g. deload card only when due; change workout secondary; Coach link quiet).
  - Preserve recovery/rest/closed/paused states and extra-rest-day behavior; accessibility-size stacking (`textSize.isAccessibilitySize`) and dynamic type.
  - Ensure `Start workout` remains thumb-reachable and all states keep clear status copy.
- [x] **Active logger** redesigned toward `02-logger.png` (source-verified; runtime visual QA pending):
  - Show `Last time` + `Suggested` + `Use suggestion` inline (not collapsed) near set input; keep `Why this suggestion?` as an accessible disclosure/tip for explanation.
  - Main weight/reps entry: large monospaced values with 44pt steppers, keyboard/focus behavior, RIR/good-form strip, set progress (e.g. `Set 2 of 4` + plate pips).
  - Primary `Log set` CTA fixed/anchored in thumb zone above home indicator; secondary `Finish` in toolbar, enabled state clear. When disabled before first working set, display explanation (“Log one set to finish”) rather than silent disabled button.
  - Completed set rows compact/editable with clear RIR; keep `Undo last set`, set history, swap/notes/etc.
  - Consolidate 8–9 item exercise tools into a standard overflow/context menu, keeping high-frequency controls visible; ensure accessibility labels/hints.
  - Avoid inconsistent exercise photo hero: remove one-off photos from core logging or use a consistent diagram/header for all exercises. Keep `DesignAssets/BarbellSquat.jpg` / `ShoulderPress.jpg` only if used consistently elsewhere; do not make layout depend on asset availability.
  - Rest timer stays local, accessible, haptic; preserve `QuickSetFeedbackInset`.
- [x] Finish flow: five-choice recovery control + separate Skip, saved-workout receipt after finish, and “Done today” state on Today:
  - Replace six-segment `Skip + 1...5` recovery picker with a five-point control + separate Skip affordance; test compact width and AX sizes.
  - Add/plan a deliberate completion beat (see Feature 1 Workout Receipt), at minimum make return to Today show a clear “Done today” state rather than just “Logged today.” If implementing full receipt, see Phase 5.
- [x] HIG references: `layout.md › Visual hierarchy`, `buttons.md › Best practices`, `accessibility.md › Mobility`, `feedback.md › Best practices`.

### Phase 4 — P1 iPad adaptation

Primary files:
- `Sources/MyWorkout/WorkoutHome.swift`
- `Sources/MyWorkout/CoachView.swift`
- `Sources/MyWorkout/WorkoutInsights.swift` (already has regular-width pattern)
- `Sources/MyWorkout/WorkoutStyle.swift` (`Page` 560pt cap)

Tasks:
- [x] Added regular-width two-column Today layout and preserved compact/AX stacking (runtime iPad QA pending).
- [x] Added regular-width Coach split layout while preserving navigation requests, consent, attachments, composer and accessibility (runtime iPad QA pending).
- [x] Source-checked Program/History/Progress split views and regular-width page caps; runtime iPad layout QA remains pending.
- [x] HIG references: `designing-for-ipados.md › Best practices`, `layout.md › Size classes`.

### Phase 5 — P2 navigation, sheets, settings, polish

Primary files:
- `Sources/MyWorkout/ProfileView.swift`
- `Sources/MyWorkout/SettingsView.swift`
- `Sources/MyWorkout/CoachView.swift`
- `Sources/MyWorkout/CoachActionViews.swift`
- `Sources/MyWorkout/WorkoutStyle.swift`
- `Sources/MyWorkout/SavedDataView.swift`, `TrainingGapSheet.swift`, `DayWorkoutPicker.swift`, `GlossaryView.swift`, `SettingsView.swift` for sheet usages.

Tasks:
- [x] Consolidated Profile/Settings navigation and removed duplicate destinations; AI provider/sharing reachable through one hierarchy.
- [x] Migrated legacy `SheetHeader` sheets to native titled navigation sheets; no `SheetHeader` usages remain. Presentation detents/drag indicators added where resizable; runtime dismissal QA pending.
- [x] Normalized dismissal labels/roles in migrated sheets.
- [x] Added pressed/highlighted `WorkoutRowButtonStyle` for custom rows and preserved selection semantics; remaining `.plain` uses are icon/selection controls with their own state styling (final device audit pending).
- [x] Added granular Workout history / Body measurements / Nutrition / Program sharing toggles in the Coach consent sheet and retained privacy copy.
- [x] Removed duplicate `.workoutFormSurface()`, normalized tab SF Symbol fill usage, and removed unused bundled fonts/assets.
- [x] HIG references: `settings.md › Best practices`, `sheets.md › Mobile (iOS, iPadOS)`, `lists-and-tables.md › Style`, `buttons.md › Best practices`, `toolbars.md › Navigation`, `generative-ai.md › Privacy`.

### Phase 6 — P2 performance

Primary files:
- `Sources/MyWorkout/MyWorkoutApp.swift`
- `Sources/MyWorkout/WorkoutDesign.swift`
- `Sources/MyWorkout/WorkoutHome.swift`
- `Sources/MyWorkout/AIProgressionStore.swift` / `WorkoutStore` as relevant (find definition: `grep -RIn "final class WorkoutStore\\|@MainActor.*WorkoutStore\\|openStorage\\|func refresh" Sources/MyWorkout Sources/WorkoutCore`)

Tasks:
- [x] Added bootstrap loading state; moved detached decode/reconcile/archive work off the first frame while keeping SQLite adapters main-actor isolated.
- [x] Removed duplicate immediate refresh; launch refresh is scheduled once.
- [x] Replaced global 30s timeline with a foreground calendar-day task; local logger/rest timer timelines remain.
- [x] Custom fonts removed from app target; nothing to register.
- [ ] HIG/quality: no direct HIG performance rule; verify with `scripts/check.sh`/Instruments if available. Parse + tests.

### Phase 7 — P3 & feature work (after remediation)

- [x] First-run onboarding implemented for new/empty installs with skip and starter program review.
- [x] Workout receipt implemented after finish save with recap and completion state.
- [x] Logger inline Last time / Suggested / Use and Why disclosure implemented.
- [x] Coach change receipts, structured proposal diff card, undo and granular consent implemented.
- [x] Program Health Map implemented under Progress → Muscles.
- [x] Gym mode, Live Activity and Watch integration implemented (device/Watch QA pending).
- [x] Equipment-aware load inventory, achievable-load suggestions and plate math implemented.
- [ ] Prefer incremental, tested slices; do not attempt all features in one unreviewed change.

---

## 4. Verification Checklist

Run after every meaningful change:

```bash
# Syntax check iOS-only SwiftUI files (adjust file list)
swiftc -parse Sources/MyWorkout/WorkoutStyle.swift \
  Sources/MyWorkout/WorkoutDesign.swift \
  Sources/MyWorkout/WorkoutHome.swift \
  Sources/MyWorkout/WorkoutLogger.swift \
  Sources/MyWorkout/CoachView.swift \
  Sources/MyWorkout/MyWorkoutApp.swift

# Cross-platform tests (Linux workaround)
swift test --build-system native --scratch-path /tmp/gym-work-tests

# Narrow test run examples
swift test --build-system native --scratch-path /tmp/gym-work-tests --filter CoachPresetTests

# Full project check (inspect script first; may require iOS SDK/tools not on Linux)
scripts/check.sh
```

- If macOS/Xcode becomes available:
  - Build native app + run Simulator tests.
  - Screenshot light/dark, iPhone/iPad, portrait/landscape, AX Dynamic Type sizes.
  - Exercise VoiceOver order/labels, Bold Text, Increase Contrast, Reduce Motion, keyboard/dismissal, swipe-to-dismiss, Refresh/Hour.
- Record what was verified vs unverified in a report; do not claim runtime verification from source-only checks.
- Re-run `impeccable critique` / `impeccable audit` only after fixes; load HIG rules before citing.
- Keep generated mockups and this handoff in sync if design direction changes.

## 5. Known Issues Reference (from 2026-12-22 critique/audit)

- [P0] Generic global alert: `MyWorkoutApp.swift:363-370`; rest alert permission ~301.
- [P1] Today stack + hidden logger suggestion + disabled Finish: `WorkoutHome.swift:459-594`, `WorkoutLogger.swift:380-407,811-895`, tools `674-762`.
- [P1] Palette/action/contrast/typography: `WorkoutStyle.swift:6-28,43-45,64-91`; `CycleViews.swift:8-20`; `WorkoutDesign.swift:13-33,54-62`; `MyWorkoutApp.swift:338-340`.
- [P1] iPad Today/Coach 560pt columns: `WorkoutStyle.swift:30,143-144`; `WorkoutHome.swift:157-178`; `CoachView.swift:75-96,418-421`; `project.yml:71`.
- [P2] Settings duplication + custom sheets/rows: `ProfileView.swift:66-82`, `SettingsView.swift:243-270`, `WorkoutStyle.swift:128-152,154-227,310-338`, `CoachActionViews.swift:538`; sheet detents 3/51, drag indicators 6/51.
- [P2] Launch main-actor work + global 30s TimelineView: `MyWorkoutApp.swift:63-89,112-145,147-162`, `WorkoutHome.swift:148-186`, `WorkoutDesign.swift:54-62`.
- [P3] Destructive primary: `CoachActionViews.swift:405-408`; six-segment recovery picker `WorkoutLogger.swift:1103-1106`; exercise photos `WorkoutDesign.swift:35-43`; duplicate modifier `WorkoutLogger.swift:1086,1091`; tab icon fill mix `WorkoutHome.swift:9-16`; unused `Inter.ttf`.
- Positive to preserve: Coach consent/review/undo/retry; VoiceOver announcements and 44pt touch targets; Dynamic Type stacking/`ViewThatFits`/`@ScaledMetric`; charts accessibility + detached computation; food-photo privacy disclosure; local contextual error copy; native TabView/NavigationStack/NavigationSplitView shell.

## 6. Current Tooling / Repo Facts

- Swift 6 package (`Package.swift`) targets iOS 17, watchOS 10; `MyWorkout` target resources copy entire `DesignAssets` folder.
- XcodeGen config: `project.yml` (targets MyWorkout, MyWorkoutWidgets, MyWorkoutWatch; `TARGETED_DEVICE_FAMILY: "1,2"`; iOS 17).
- Test command: `swift test`; on Linux use `swift test --build-system native` as documented in `README.md`.
- `scripts/check.sh` exists (read before running; may be heavy or need unavailable SDKs).
- No `docs/` directory currently (files deleted in git status). Don’t restore unless asked.
- Pre-existing modifications are extensive; always inspect `git diff` before editing shared files.
