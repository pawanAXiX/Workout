# 001 — Continue without visual execution

Date: 2026-11-27. Status: historical; execution workflow superseded by decision 004 and current GOAL.md.

The owner explicitly instructed: “even if there is no mac available to test, do it (don't test visually) but do it in code level.” This supersedes the earlier stop at the macOS visual gate. Git remains skipped by owner instruction.

Continue source audits, original implementation, meaningful domain/storage tests and Linux iOS cross-builds. Keep prepared simulator tests for later execution. Do not label screenshots, rendered layout, VoiceOver/Voice Control, physical integrations or simulator tests passed. No simulated screenshots or static source assertions substitute for runtime evidence. Preserve the full requested product scope; report residual verification separately.

Priority is data preservation. Fix independently verified data-safety defects while the broader source audit and comparison continue. This is remediation, not permission for untested broad refactoring or a claim that a phase's original visual exit passed.
