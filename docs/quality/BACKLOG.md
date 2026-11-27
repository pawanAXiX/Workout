# Ranked production backlog

Current owner-operated iPhone workflow: GOAL.md and decision 004. R0 remains owner-unverified. This is the Phase 1 ranked backlog. Source audit covers all named flows; reference comparison documents evidence and reuse boundaries. Visual/runtime acceptance remains unverified. While R0 is pending, continue only independent work and stay at most one test round ahead. No P0 is asserted without evidence.

| Order | ID / severity / phase | Acceptance criteria | State |
| --- | --- | --- | --- |
| 1 | A01 P1 / 2 | Recovery snapshot precedes journal/schema mutations; includes committed WAL; unavailable backup prevents upgrade; schema/record migrations roll back; corrupt/future databases preserved; versions 0–2 tested | Implemented, 9 migration tests pass; iOS build passes |
| 2 | A02 P1 / 2 | Unavailable storage shows explicit recovery state; retry cannot overwrite unread data; recovery export offers original files without logging successfully | Implemented; export tests and source guards, runtime recovery UI unverified |
| 3 | A03 P1 / 2 | Extract characterized store codec and mutation boundary; duplicate/missing record IDs throw rather than trap; preserve all historical snapshots | Codec extraction and corruption tests done; command boundary remains open |
| 4 | A04 P1 / 2 | Measure fixture load/save/chart/export; budgets documented; incremental writes verified; database/image/network work off main actor | Host benchmark and section-write tests done; off-main database and product budgets remain open |
| 5 | A05 P2 / 2 | Strict concurrency/source warnings clean; safe log categories; local checks fail for tests/warnings/secrets; Git/remote CI remains owner-skipped | Open |
| 6 | A06 P2 / 3 | Token spec and navigation map current; increased contrast variants quantified; shared state components; five tabs retained; landscape and regular-width adaptation compile | Open |
| 7 | A07 P2 / 4 | Every source screen has explicit empty/error/long-content paths, labeled actions and adaptive entry; charts have descriptors and text; localization/RTL resources packaged | Open; visual checks unverified |
| 8 | F01 P1 / 5 | Brief skippable setup with units/goal/schedule/equipment/program-or-import; all editable later; old users/backup decode safely | Open |
| 9 | F02 P1 / 5 | kg/lb and cm/in canonical conversions; display-unit change never changes stored history; unit-aware input/increments/plates; roundtrip tests | Open |
| 10 | F03 P1 / 5 | Existing past edit/delete retained; targeted Undo preserves intervening work; totals/PR/recommendations update; backup/reopen tests | Partly present |
| 11 | F04 P1 / 5 | Warmup/working/drop/failure/AMRAP/myo semantics; time/distance; metrics/history/export support; legacy decoding and tests | Open |
| 12 | F05 P2 / 5 | Duplicate-name suggestions; explicit merge preserves occurrence IDs/snapshots; confirmed per-exercise history deletion; atomic persistence | Open |
| 13 | F06 P2 / 5 | PR moment and recap share common calculations; image card and equivalent share text; no automatic external send | Partly present (text recap) |
| 14 | F07 P1 / 5 | Real Strong/Hevy/Fitbod files retained as fixtures with permission; format detection, mapping, preview, rejection/rollback, no invented columns | Blocked on real samples; independent work continues |
| 15 | F08 P2 / 5 | Original or documented permissive muscle map with accessible labeled-list equivalent; no copied/provenance-unknown anatomy | Open |
| 16 | F09 P1 / 5 | Export offered first; explicit delete-all confirmation; clear related data/local chats/keys/caches/cancel pending work; atomic persistence and no cloud resurrection | Open |
| 17 | R01 P1 / 6 | Privacy/usage descriptions and localization resources actually in IPA; no unsupported packaged integration claims | Open |
| 18 | R02 P1 / 6 | Stress interruption/storage/offline/timezone/import/repeated taps and upgrade; hostile independent review findings fixed; docs and new release artifact/hash | Open |

Original simulator matrix, visual layout, accessibility runtime checks, physical integrations and real-account checks remain deferred/unverified. They must not be converted into source-only “passed” claims.
