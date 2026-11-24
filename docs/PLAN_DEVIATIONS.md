# Implementation plan deviations

- The repository began with no commits and an unborn master branch. P0-T1 preserves all existing 3.0 source in a baseline commit on the requested feature/v3.1 branch. Later comparisons use 83a5fbf.
- Both persistence backends implement WorkoutDatabase using keyed JSON payload records. Additive domain fields are stored in those payloads and the index. Separate SQLite columns and SwiftData properties for every domain field would duplicate the existing representation.
- Native SwiftData and iPhone UI execution require Apple devices or macOS. Those checks are recorded separately from Linux test results.
- CSV fixture generation compiles the current Foundation-only CSV exporter directly from WorkoutExport.swift alongside the shared domain. The PDF and SwiftUI export wrappers require iOS.

## Owner direction on checks

After P1 the owner explicitly requested all phases be implemented without further checks, with device and feature testing performed by the owner afterward. This overrides per-task review gates and the final independent review/test gates. Compilation continues as needed to create the IPA. No unrun device result is called a pass.

The initial P0 discovery tasks were grouped into one discovery commit. The baseline had no main branch. The discovery fixture contains four training sessions and one recovery record. Related later tasks are grouped into implementation commits.

## Phase 2 representation

Day overrides carry an optional stable step UUID alongside the specified step index. This preserves a selected step when the program is reordered and removes the override if that step is deleted. Existing indexed backups remain readable.

## User direction after the verification gate

The user explicitly asked to implement every remaining phase and perform their own checks afterward. Device QA and repeated per-task verification are deferred. Development continues through the remaining scope. Final packaging still requires compilation to produce the IPA.

## Phases 3 and 4

The logger reuses the existing added-exercise representation, Exercise.isOptional, for extras. An additive isExtra key distinguishes general additions. Existing history, volume, personal records, muscle coverage, and backups already consume session exercises.

The existing muscle vocabulary has nine broad groups. Catalog muscles are mapped to those groups as requested. Rear delts map to Shoulders, upper/lower back and traps to Back, forearms to Biceps, and adductors to Quads. The catalog's abdominal entries map to the existing trunk group Back. These broad labels can be edited by the user.

## Google setup

Google's device authorization documentation was read on 24 November 2026 and lists drive.appdata among allowed scopes. Device-code sign-in is implemented as planned. Google Cloud project setup remains the app owner’s responsibility. At the owner’s follow-up request, client ID and client secret are entered and saved from Settings → Google, rather than compiled into the app. Both values use ProtectedSecrets and stay outside backups. No owner account or credentials are invented.

## Coach integration

The built-in program is editable in place in the existing editor, so Coach uses saveProgram without duplicating it. Proposal and undo metadata commit in the same repository transaction as program edits. Undo also refuses to overwrite a later manual edit. Chat and consent are local keyed payload records shared by the SQLite and SwiftData backends and excluded from TrainingLog exports.

The verbatim prompt example names Lower Back, while the existing vocabulary has only Back. The validator intentionally retains the existing vocabulary and rejects unsupported group names, presenting Ask the Coach to fix this. It never invents a new muscle group to make a suggestion valid.

The existing repository is synchronous on MainActor. The implementation retains that repository API and its transaction behavior. New network requests and bulk chart/context/example/Google-backup preparation run asynchronously or in detached work. Moving the entire existing store to an actor would require a broader persistence refactor than this plan permits. Large local saves still use the existing synchronous store path and need device performance assessment.

Optional P9-T4 browser OAuth and P13-T3 streaming are omitted: the plan explicitly makes these contingent on successful device checks of the primary flows, which the owner deferred. Device-code OAuth and non-streaming chat are implemented.
