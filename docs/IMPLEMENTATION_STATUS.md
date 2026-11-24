# My Workout implementation status

## Completed on Linux

- Baseline source preserved on feature/v3.1 in commit 83a5fbf.
- Baseline tests and release IPA build passed.
- Code map, build notes, initial diagnosis, plan deviations, and manual QA log created.
- Full 3.0 backup fixture and history CSV fixture generated using existing encoders.
- Regression test restores five history entries, twelve working sets, three body measurements, and two programs.
- Projection start day and mode are additive optional backup fields in settings.
- Both storage backends persist these preferences through their existing index payload.
- Projection date and mode controls save immediately. Reset restores today and current-step mode.
- Old saved dates display today while retaining the saved mode.
- Local calendar DayKey parsing rejects invalid dates.
- Fourteen Linux tests passed, including fixture restoration and projection backup round-trip.
- iOS release cross-build passed after the projection changes.

## Required verification before continuing

P1 requires repository reopen tests under both native SwiftData and SQLite, plus the Appendix G-1 force-quit test on an iPhone. The Linux shared-domain round-trip checks passed. Native runtime checks and the iPhone test remain NOT RUN (needs device).

## Remaining scope

Phases 2 through 13 are pending. This includes changing workouts by date, general extra exercises, muscle captions, expanded Insights, glossary, file formats and CSV import, nutrition, Google backup, AI provider management, Coach chat, proposal application, and final release validation.

Google backup also requires the owner-provided Google Cloud OAuth configuration described in Appendix H of IMPLEMENTATION_PLAN.md. No Google credentials have been configured.

The existing dist/MyWorkout-3.0.ipa remains the released artifact. The updated cross-build at xtool/MyWorkout.ipa is an intermediate build and retains version 3.0.
