# Owner verification — iPhone rounds

The active contract is GOAL.md: no Mac, simulator or UI automation. The owner operates My Workout Test on an iPhone through LiveContainer. Do not request macOS setup or describe a compiled screen as verified.

## Current handover

R0: `docs/quality/rounds/R0/TEST-SHEET.md`, `RESULTS.md`, `screenshots/` and `ARTIFACT.json`. About 35–45 minutes, 25 checks. Test identity: My Workout Test / com.myworkout.traininglog.test. Back up the real app first; add the test app separately and do not replace the real app. All device checks remain NOT RUN until the owner reports them and screenshots are inspected.

## Subsequent rounds

- R1: data upgrades, restore/reopen, interruption, durable logging, historical corrections and recalculation, including large sample timings. Prepare only independent work while waiting for R0; stay at most one round ahead.
- R2: navigation/design changes after their source work, with exact iPhone settings and screenshots.
- R3a–c: Today/logger, Program/History/Progress, then Nutrition/Coach/Profile/Settings. Each sheet gives specific VoiceOver, Voice Control, text-size, contrast and motion on/off steps. Optional keyboard/Switch Control checks remain explicitly optional/unverified.
- R4: small feature batches with focused domain/backup checks and only affected UI retests.
- R5: final candidate; restore a private build-51 backup into the separate test app and check daily flows. Replace the real app only after R5 passes and a fresh full backup is saved.

No round is pre-marked passed. SKIP stays unverified. Never request a real backup or credentials in chat. Results and synthetic screenshots may be attached; inspect every provided screenshot and record actual outcomes in QA_LOG.md.

## Services and other devices

Widgets, Watch, Live Activities, Control Center, HealthKit, iCloud, notifications, native entitlements, LiveContainer re-signing, Google account flows and real-provider quality are unverified unless explicitly tested in a later owner round. Automated checks use stubs. The separate test target blocks HTTP and native integrations, so it cannot prove live-service behavior. Real account/provider checks are solely owner-operated if chosen, and paid services are not required for R0. Untested iPads and settings remain unverified; R0 asks whether an iPad is available.
