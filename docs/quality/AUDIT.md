# Source audit — production finish

Reviewed 2026-11-27. Code-level execution is authorized by decision 001. No rendered screens have been inspected. Severity refers to verified code behavior or missing implementation; clipping, hierarchy, focus order, gesture usability, contrast in rendered contexts and runtime performance remain unverified across every screen. Screen inventory is in SCREEN-INVENTORY.md.

## Summary

Needs work. The app already has related persistence, explicit food-photo review, configurable nutrient definitions and historical corrections. The highest verified gap is missing recovery copies before database upgrades. The audit below is source evidence, not a visual accessibility rating.

## Critical findings

The two findings below describe the initial source audit. Both now have built code remediation and passing local tests (see decisions 002/003 and the R0 artifact record). Their device/owner checks remain unverified. The historical descriptions are retained to explain the changes, not to assert that the current initializer still lacks recovery controls.

- **A01 / P1 / High — Upgrade recovery.** `Sources/WorkoutStorage/SQLiteWorkoutDatabase.swift`, initializer: executes schema creation/ALTER during open without an automatic consistent pre-migration database snapshot. Schema setup is also outside one transaction. A failed upgrade lacks a preserved original. Fix: online SQLite snapshot before any schema mutation, fail closed on backup failure, transactional DDL, version/rollback/WAL preservation tests. Engineering judgment under GOAL.md data-safety requirement.
- **A02 / P1 / High — Database error recovery.** `Sources/MyWorkout/MyWorkoutApp.swift`, initializer/catch: preserves failed database by disabling writes, but presents a default training view and a generic error alert without an export/retry recovery surface. Fix: explicit unavailable state with safe recovery/export and no successful logging affordance.

## Improvements by screen and flow

| Flow | Source evidence / verified gap | Severity | Acceptance / fix |
| --- | --- | --- | --- |
| Onboarding | App constructs WorkoutHome directly; ProjectionSettings has no onboarding state | P1 High | Brief skippable setup; older users retain data and can reopen choices |
| Today | WorkoutHome has five native tabs and current-session routes | P2 Medium | Preserve one-tap start/resume; characterize interruption/relaunch |
| Logger | WorkoutLogger 872 lines; store commit validates/encodes entire log synchronously on main actor | P1 High | Characterize saves, isolate persistence work and measure three-year fixture before refactoring |
| Rest timer | Deadline persisted in StoreIndex; notification scheduling in WorkoutStore | P2 Medium | Characterize rollover/interruption; retain visual and spoken result; device checks open |
| Finish / summary | Existing finish and recap/share text; no rendered share-card feature | P2 Medium | Shared summary calculations, accessible PR moment, exportable image with text alternative |
| Program / management | ProgramManagementView and ProgramEditor share TrainingLog domain; relational steps/placements | P2 Medium | Preserve snapshots; test duplicate/reorder/delete and active-draft protections |
| Add / swap exercise | Existing placement/catalog identities and valid swap path | P2 Medium | Characterize logged-set protections; detect likely duplicate names and offer explicit merge |
| Supersets | Supersets.swift stores pairing; logger alternates required sets | P2 Medium | Preserve uneven pair behavior and warmup semantics; label grouping accessibly |
| Equipment | EquipmentProfilesView persists optional profiles in settings | P2 Low | Keep explicit selection and “requires review” for unknown equipment |
| History / editing | HistoricalWorkoutEditor, SavedDataEditing tests already implement past edit/delete and derived recalculation | P1 High | Add Undo with conflict protection; replace swallowed delete-set error (`try?`) with visible failure |
| Progress / charts | TrainingCharts and ChartAccessibility provide AX descriptors | P2 Medium | Verify every chart has descriptor plus table/text equivalent; no claim of audio rendering |
| Nutrition | NutritionView persists meals and dynamic nutrient definitions | P2 Medium | Keep totals derived from current entries; custom-unit conversion must preserve values |
| Food photo | FoodPhotoView uses camera/PhotosPicker/Files, strips metadata through resize/JPEG, previews before explicit estimate/save | P2 Medium | Move image preparation off main actor; cancellation must not apply stale results |
| Body metrics | BodyMetricsView and measurement domain edits persist | P2 Medium | Canonical cm/kg with cm/in and kg/lb input/display; preserve dates and recalculation |
| Coach / action cards | Existing validated Core actions, action review and provider consent | P2 Medium | Keep 117 registered tools; tests must cover stale context, permission and atomic multi-actions |
| Consent / sharing | CoachWorkspace provider consent and context filters exist | P2 Low | Retain explicit send; never include provider keys in backups or fixtures |
| Video guides | Search/player and saved catalog present; network/provider failures handled locally | P2 Medium | Preserve cancellation, offline recovery and explicit external navigation |
| Plates | TrainingTools supports kg plates and preferences | P2 Medium | Unit-aware bars/plates/increments without conversion drift |
| Glossary | GlossaryView supplies local terminology | P2 Low | Preserve local/offline readability; localized terminology remains open |
| Profile | ProfileView routes to measurements, connections and files | P2 Medium | Settings must be reachable consistently; no new tab |
| Settings | SettingsView lacks search; several sheets/file flows and scattered `try?` | P2 Medium | Search single-home settings; surface export failures without discarding drafts |
| Providers | AIProviderSettings stores definitions while SecretStore protects credentials | P2 Medium | Test edits/deletes and cache invalidation; no paid calls |
| Backup / restore | Validated full restore and FK-checked transactional writes exist | P1 High | Recovery snapshot, old-version coverage, corrupt/newer DB preservation, all-or-nothing apply |
| Import / export | Native history CSV preview exists; Strong/Hevy/Fitbod real samples absent | P1 High | Build new adapters only from real samples; preview/mapping/atomic apply; owner sample dependency |
| Saved data | SavedDataView exposes entity editing/deletion; library soft-delete retains history | P1 High | Add deliberate export-first delete-all and explicit exercise-history deletion |
| Device adaptation | IPA declares only portrait on iPhone; Page caps readable width at 560 and five tabs remain | P2 Medium | Add landscape declaration and regular-width sidebar/split treatment without dropping tabs |
| Theme / accessibility | WorkoutStyle has dynamic text and contrast/transparency fallback; Palette custom colors have only light/dark variants | P2 Medium | Explicit increased-contrast tokens; calculate role contrast; complete source labels and no forced text limits |
| Localization | User-facing literals distributed through SwiftUI and exports | P2 Medium | Export-compatible localization resources, locale parsing/formatting, RTL-friendly layouts |

## What works

Keep catalog IDs separate from historical snapshots, deferred FK checks during transactions, validated domain actions shared by manual editors and Coach, explicit review-before-save for nutrition/AI, system camera/Photos/Files pickers and native tabs. No competing navigation system is needed.

## Guideline basis

Read `.design-rules/SKILL.md`, code-audit reference and HIG accessibility, layout, typography, color, designing-for-ios, onboarding, entering-data, tab-bars, sheets, charting-data, split-views and undo-and-redo. Relevant direct guidance:

- `layout.md › Adaptability`: “Be prepared for text-size changes.” Use flexible stacks and growing rows; rendered fit remains unverified.
- `typography.md › Using system fonts`: “Consider using the built-in text styles.” Preserve system-scaled type.
- `color.md › Best practices`: “Make sure all your app’s colors work well in light, dark, and increased contrast contexts.” Add explicit token variants; calculate contrast separately from image inspection.
- `undo-and-redo.md › Best practices`: “Show the results of an undo or redo.” Name the operation and protect against intervening changes.
- `onboarding.md › Best practices`: brief prerequisite setup; do not block existing users behind a long tutorial.

These citations guide source changes. Every visual/runtime conclusion remains unverified under the owner's instruction.
