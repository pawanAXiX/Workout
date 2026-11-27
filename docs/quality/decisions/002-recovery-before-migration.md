# 002 — Preserve a consistent original before database changes

Date: 2026-11-27. Status: implemented; storage/codec tests and iOS cross-build passed. Further changes retain separate current build evidence.

Keep schema version 3 and the existing relational/JSON graph. Before opening an existing older database for schema setup, or adding the previously missing typed calorie column, create a uniquely named recovery SQLite snapshot beside the original in a private `*.migration-backups` directory. Use SQLite's online-backup API so committed WAL pages are included. Validate the snapshot with integrity_check. Do not overwrite or prune previous recovery copies. If no valid recovery copy can be made, throw a recovery error before schema/journal changes.

Check future schema versions before changing journal mode. Prepare CREATE/ALTER schema changes inside one transaction; retain the existing transaction for relational record migration and version update on the first save. Failed setup or writes roll back. No migration rewrite is performed merely to normalize more fields.

When startup cannot open/decode/persist the database, show recovery controls and stop automatic refresh/backups. Export copies of the known original SQLite/legacy SwiftData files, sidecars and snapshots only while app storage is unavailable, using a private temporary directory. This diagnostic export is not silently restored or described as a validated JSON backup. Originals stay in place. The user explicitly chooses where to share; secrets in protected storage are excluded.

Costs: upgrade snapshots need extra storage, with no automatic pruning. This deliberately favors preserving data. Device low-storage, file-protection and share-sheet behavior remain unverified on this Linux host. Tests exercise backup destination failure, transactional failure, legacy versions, committed WAL, current-version column repair and byte preservation of future/corrupt databases.
