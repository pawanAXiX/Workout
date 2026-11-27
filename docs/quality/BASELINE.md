> Historical baseline record. The current execution contract is owner-operated iPhone rounds (decision 004), not a macOS gate. See PROGRESS.md and rounds/R0 for current counts, Git status and verification. Earlier decisions below describe the session at the time of baseline capture.

# Phase 0 baseline — verified 27 November 2026

The contract names build 51 as its baseline. The authoritative checkout and retained IPA are already **3.4.1 (52)** from the preceding work; those changes have been preserved. No rollback to build 51 or database rewrite was performed.

| Contract starting fact | Current evidence |
| --- | --- |
| SwiftUI / iOS 17 / SQLite 3 / no third-party packages | Package.swift, MyWorkoutApp.swift, SQLiteWorkoutDatabase.swift; inspected |
| Swift 6.4.2 / SDK 27.2 / xtool release | Fresh baseline logs; release build passed |
| 162 tests | Outdated: fresh baseline run passed 174 existing tests; current debug fixture additions bring the suite to 176 |
| No visual verification | Still true: no actual simulator/device screenshots or audit run; owner confirms no Mac |
| IPA lacks privacy/localization/assets/extensions | Retained build-52 archive inspected; privacy manifest, Assets.car, widget and Watch packages absent. Native source/configuration files existing in the repository do not prove packaging |
| iPhone and iPad; iPhone portrait | Retained Info.plist declares families 1 and 2; portrait iPhone; four iPad orientations |
| Past-workout editing absent | Outdated: build-52 HistoricalWorkoutEditor and SavedDataEditing are present; existing tests cover corrections/deletions and recalculation |
| Coach 102 tools | Outdated: 117 tools; current registry test passed |
| Feature guide contradictions | Still present: historical sections retain old labels/styles/tool counts alongside recent additions; full rewrite belongs to the later contract phases |

Other suspected feature gaps have not been declared resolved or started in this phase. Phase 1 comparison/audit, Phase 2 architecture changes, visual work and Phase 5 product features remain behind the Phase 0 exit gate.

## Owner decisions

- “skip git”: no new branch, commits, GitHub configuration, push or CI run.
- “No Mac is available”: local macOS runner preparation is possible; actual simulator compilation, screenshots, audits and review are blocked.

## Data boundary

No real app store, account or paid provider was used for these checks. Existing source changes and retained release packages remain in place. Debug QA fixtures are restricted to a distinct simulator bundle and in-memory SQLite. Test fixtures are synthetic, and existing backup fixtures are loaded unchanged through source-relative or test-bundle resource lookup.

Machine-readable package facts and hashes: `evidence/phase0/baseline.json`. Logs: `linux-tests.log`, `linux-release.log` and subsequent local checks in the same evidence directory.
