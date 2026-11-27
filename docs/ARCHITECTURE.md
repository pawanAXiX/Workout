# Architecture and measured limits

Updated 2026-11-27. Current acceptance gate: Phase 0/R0 under the owner-operated iPhone contract. Earlier data-safety preparation is present as a built candidate; Phase 2 acceptance still requires R1. This describes code, not completed architecture acceptance.

## Boundaries

- `WorkoutCore`: Foundation-only domain models, validation, progression/insights, schema-driven nutrition, Coach action decoding/validation and the pure `TrainingLogArchive` codec. No SwiftUI/UIKit/SQLite import. HTTP behavior is behind HTTPClient and tests use stubs.
- `WorkoutStorage`: Foundation/CSQLite persistence protocol and SQLite implementation. It does not import the app UI. The hybrid model intentionally keeps JSON value objects beside related programs/steps/placements/sessions/sets, nutrition definitions/amounts, measurements and local Coach conversations.
- `WorkoutSystem`: wire values and widget bridge. Platform integration lives in MyWorkout adapters.
- `MyWorkout`: main-actor observable store, SwiftUI, protected credentials, networking adapters, Health/cloud/notification/device integration and file sharing.

`WorkoutStore` still coordinates too much. Manual editors and Coach use validated TrainingLog operations then store.commit; some UI mutations still call update with closures. This is not yet the final typed command boundary. Record codec extraction reduced app-level persistence code and makes corruption/legacy roundtrips testable on Linux.

## Persistence guarantees

1. Domain changes are copied/validated before saving; the visible log changes only after database.write succeeds.
2. The codec emits separately timestamped typed records. App diffs encoded rows against its last saved rows, so unchanged historical workout rows are not rewritten for a newly logged set.
3. SQLite writes use BEGIN IMMEDIATE, deferred FK checks, explicit foreign_key_check, commit/rollback and schema version 3. Schema setup now uses a separate transaction. Version checking precedes journal changes. Current schemas with missing required tables are rejected instead of silently recreating lost data. Reads check FK integrity before reconstructing the graph.
4. Before an existing earlier-version schema, or the known missing-calorie-column repair, SQLite's online-backup API creates and integrity-checks a private recovery copy including committed WAL pages. Backup failure aborts before schema/journal mutation. Snapshots are unique and not pruned. See decision 002.
5. After a successful write the storage connection caches serialized index sections for nutrition, guides and day overrides. An unrelated index revision skips rebuilding identical sections. Cache updates only after COMMIT, is cleared when index is removed, and is invalidated if SQLite data_version indicates a different connection committed. Failed transactions never advance it. This cache is an optimization; the persisted tables remain authoritative.
6. Startup read/decode failures block logging and automatic backup scheduling. Recovery offers retry and explicit export of originals/sidecars/snapshots. It never treats nonempty records without an index as a fresh install.
7. `TrainingLogArchive` rejects duplicate/missing/mismatched record references rather than constructing a trapping UUID dictionary. Local chats are kept outside the domain archive; credentials are never encoded there.

## Performance budgets and evidence

Evidence: `docs/quality/evidence/phase2/performance.json` (before section-write optimization) and `performance-after.json` (after), with Swift logs. Benchmark command (the body now also runs during ordinary tests):

```sh
MYWORKOUT_BENCHMARK_OUTPUT="$PWD/docs/quality/evidence/phase2/performance-after.json" swift test --build-system native --scratch-path /tmp/myworkout-production-baseline --filter threeYearStorageAndCalculationBenchmark
```

The synthetic fixture contains 548 workouts, 9,864 working sets and 1,095 nutrition entries. The benchmark exercises actual archive encode/decode, SQLite writes/read, chart calculations and JSON export. It is a Linux debug host benchmark, not phone launch, UI scrolling or frame timing. Initial measured values: initial insert 1,359 ms; read/decode 1,462 ms; validation/encode/diff 160 ms; incremental SQLite write 94 ms; charts 23 ms; full JSON export 141 ms. Two rows change for a new active workout; zero historical workout rows change.

Host regression ceilings in the test: read/decode and validate/encode/diff under 5 s, incremental write under 2 s, charts under 1 s, JSON export under 5 s. These broad regression limits do not imply UI responsiveness. Product targets: main-thread command handling under 50 ms, visible durable set-save feedback under 150 ms, usable cold launch under 1 s on a representative supported phone, and responsive History scrolling within a frame budget. These product targets are **not met/verified** by host evidence; synchronous validation/encoding and main-actor SQLite remain open work.

The controlled filtered after-run measured SQLite writes at 126 ms, read/decode at 1,375 ms and validation/encoding at 139 ms. Trigger tests prove unchanged nutrition rows are no longer deleted; this host timing does **not** establish a speed improvement. Data-version invalidation and rollback are tested. Full-suite concurrent measurements are retained separately and are not a controlled comparison.

Photo camera JPEG conversion and the shared thumbnail/metadata preparation now run in detached tasks, with cancellation checked before applying a result. Files reads already use a background task. This is source and cross-build verification; device image memory/latency remains unverified.

## Remaining Phase 2 work

- Characterize and migrate every mutation to one injected typed command boundary.
- Move database work off the main actor without optimistic unsaved state, racing saves or changing manual/Coach semantics. Preserve ordering and explicit durability results.
- Profile release/device paths when available; Linux measurements cannot prove launch/scrolling budgets.
- Split oversized logger/Coach/storage files by coherent responsibility after characterization.
- Complete typed error/recovery coverage, privacy-safe local logging categories and warnings/secrets local gate. Git/hosted CI remains owner-skipped.
- Preserve all prior schema/fixture tests and complete upgrade coverage across the supported fixture inventory.

No schema version or production bundle identity changed during this work. No new dependency, entitlement, analytics or network destination was introduced.
