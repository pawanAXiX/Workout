# Implementation plan deviations

- The repository began with no commits and an unborn master branch. P0-T1 preserves all existing 3.0 source in a baseline commit on the requested feature/v3.1 branch. Later comparisons use 83a5fbf.
- Both persistence backends implement WorkoutDatabase using keyed JSON payload records. Additive domain fields are stored in those payloads and the index. Separate SQLite columns and SwiftData properties for every domain field would duplicate the existing representation.
- Native SwiftData and iPhone UI execution require Apple devices or macOS. Those checks are recorded separately from Linux test results.
- CSV fixture generation compiles the current Foundation-only CSV exporter directly from WorkoutExport.swift alongside the shared domain. The PDF and SwiftUI export wrappers require iOS.
