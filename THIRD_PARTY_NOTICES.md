# Third-party notices and research boundaries

Production-finishing work reviewed 2026-11-27 introduces no third-party package dependency, copied source, translated copyleft implementation, external dataset or borrowed media. Package.swift remains dependency-free apart from platform/system modules. New recovery/codec code is original and calls the platform SQLite C API.

Research only: Ischys (MIT), Iron (GPL-3.0), LiftLog/Liftosaur/openGym/wger (AGPL-3.0), free-exercise-db (Unlicense), UpLift (MIT) and PUSH (proprietary). Exact license/source links and scope are in `docs/quality/COMPARISON.md`. License text was inspected before decisions. No permission to reuse images is inferred from a repository's code license. No protected PUSH wording, branding, artwork or layout is shipped by this work.

SQLite's online-backup API documentation was consulted, not its example implementation copied: https://www.sqlite.org/c3ref/backup_finish.html and https://www.sqlite.org/backup.html . SQLite is the existing system library, not a newly vendored binary.

This record covers changes made during production finishing. A final inventory of all pre-existing assets, bundled datasets and native-extension resources remains part of the release audit; this file does not assert provenance for assets that have not been inspected.

The Plate Logic UI uses Apple system fonts; the formerly bundled Roboto and Inter fonts are no longer shipped. The original design-reference assets and font licenses are retained under `Design/ReferenceAssets`, outside the app targets.
