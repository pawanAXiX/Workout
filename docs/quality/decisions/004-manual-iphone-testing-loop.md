# 004 — Owner-operated iPhone rounds supersede simulator gating

Date: 2026-11-27. Status: current owner contract in GOAL.md.

The current goal explicitly states there is no Mac, simulator or UI automation. Build the separate test app and Test Lab; provide bounded manual iPhone test rounds. R0 requires an installed test build and reviewed owner screenshots. Phase 1 source audit/comparison may proceed while waiting; stay at most one round ahead. Built is distinct from owner-verified.

This supersedes decision 001's provisional execution workflow, old simulator prerequisite documents and the earlier no-Git preference. The newly set goal explicitly requests local working commits on finish/production. That branch was created without discarding any current changes. Do not push or publish. Existing staged design-rule submodule metadata is left outside implementation commits.

The old simulator preparation remains historical, unused tooling and its tests remain intact. It is not an active dependency or evidence of UI execution. The active entry point is scripts/check.sh, the isolated My Workout Test IPA and docs/quality/rounds/R0. No physical/account check passes until the owner reports it; inspect every supplied screenshot before recording visual findings.

The first checkpoint also preserves the app's extensive pre-existing uncommitted source work, which the earlier owner instruction kept out of Git. All current source is tested as a whole; commit descriptions must not imply those earlier features were newly implemented as part of the Test Lab change.
