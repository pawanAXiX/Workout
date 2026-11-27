# 003 — Avoid unrelated tracking rewrites

Date: 2026-11-27. Status: implemented; characterization/rollback tests passed.

A three-year-fixture benchmark and a BEFORE DELETE trigger test confirmed that changing an unrelated index field deleted/reinserted every nutrition entry and amount. Workout history rows were already diffed independently. Keep that existing record diff, and compare the normalized index's nutrition, guide and day-override sections on the storage connection.

Cache only serialized values from a successfully committed transaction. A failed write leaves the previous cache intact. Delete/index replacement resets relevant cache state. SQLite PRAGMA data_version on this same connection detects commits from other connections and invalidates the cache; no cross-connection version comparisons are used. The next write then rebuilds sections from the supplied authoritative candidate. A test modifies data through another SQLite connection and verifies stale cache values cannot suppress the write.

The optimization avoids deletes/inserts, not all validation/encoding. The controlled host benchmark did not show an end-to-end speedup (94 ms SQLite write before, 126 ms after under differing host load). Do not claim responsiveness or product budgets passed. Main-actor validation/encoding/SQLite remains the next architecture task.

Reference: https://www.sqlite.org/pragma.html#pragma_data_version . No external implementation copied.
