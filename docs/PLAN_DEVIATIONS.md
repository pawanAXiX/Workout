# Implementation plan deviations

- The repository began with no commits and an unborn master branch. P0-T1 preserves all existing 3.0 source in a baseline commit on the requested feature/v3.1 branch. Later comparisons use 83a5fbf.
- Both persistence backends implement WorkoutDatabase using keyed JSON payload records. Additive domain fields are stored in those payloads and the index. Separate SQLite columns and SwiftData properties for every domain field would duplicate the existing representation.
- Native SwiftData and iPhone UI execution require Apple devices or macOS. Those checks are recorded separately from Linux test results.
- CSV fixture generation compiles the current Foundation-only CSV exporter directly from WorkoutExport.swift alongside the shared domain. The PDF and SwiftUI export wrappers require iOS.

## Verification gate

P1 is implemented for the existing keyed payload persistence path, including both backend representations. Linux domain tests verify backup compatibility and projection results. The required native SwiftData repository reopen test and force-quit iPhone test remain unverified because this environment cannot run Apple's frameworks. The plan requires those checks before declaring P1 done. Work beyond that gate is pending. No 3.1 release artifact is designated complete.

The initial P0 discovery tasks were grouped into one discovery commit. The baseline had no main branch. The discovery fixture contains four training sessions and one recovery record.

## User direction after the verification gate

The user explicitly asked to implement every remaining phase and perform their own checks afterward. Device QA and repeated per-task verification are deferred. Development continues through the remaining scope. Final packaging still requires compilation to produce the IPA.

## Phase 2 representation

Day overrides carry an optional stable step UUID alongside the specified step index. This preserves a selected step when the program is reordered and removes the override if that step is deleted. Existing indexed backups remain readable.

## User direction after the verification gate

The user explicitly asked to implement every remaining phase and perform their own checks afterward. Device QA and repeated per-task verification are deferred. Development continues through the remaining scope. Final packaging still requires compilation to produce the IPA.

## Phases 3 and 4

The logger reuses the existing added-exercise representation, Exercise.isOptional, for extras. An additive isExtra key distinguishes general additions. Existing history, volume, personal records, muscle coverage, and backups already consume session exercises.

The existing muscle vocabulary has nine broad groups. Catalog muscles are mapped to those groups as requested. Rear delts map to Shoulders, upper/lower back and traps to Back, forearms to Biceps, and adductors to Quads. The catalog's abdominal entries map to the existing trunk group Back. These broad labels can be edited by the user.

## Google setup

Google's device authorization documentation was read on 24 November 2026 and lists drive.appdata among allowed scopes. Device-code sign-in is implemented as planned. GoogleConfig remains empty because the plan assigns Google Cloud project setup and credentials to the app owner. The shipped interface explains the missing configuration. No owner account or credentials are invented.
