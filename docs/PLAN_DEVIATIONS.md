# Implementation plan deviations

- The repository began with no commits and an unborn master branch. P0-T1 preserves all existing 3.0 source in a baseline commit on the requested feature/v3.1 branch. Later comparisons use 83a5fbf.
- Both persistence backends implement WorkoutDatabase using keyed JSON payload records. Additive domain fields are stored in those payloads and the index. Separate SQLite columns and SwiftData properties for every domain field would duplicate the existing representation.
- Native SwiftData and iPhone UI execution require Apple devices or macOS. Those checks are recorded separately from Linux test results.
- CSV fixture generation compiles the current Foundation-only CSV exporter directly from WorkoutExport.swift alongside the shared domain. The PDF and SwiftUI export wrappers require iOS.

## Verification gate

P1 is implemented for the existing keyed payload persistence path, including both backend representations. Linux domain tests verify backup compatibility and projection results. The required native SwiftData repository reopen test and force-quit iPhone test remain unverified because this environment cannot run Apple's frameworks. The plan requires those checks before declaring P1 done. Work beyond that gate is pending. No 3.1 release artifact is designated complete.

The initial P0 discovery tasks were grouped into one discovery commit. The baseline had no main branch. The discovery fixture contains four training sessions and one recovery record.
