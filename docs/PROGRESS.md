# Production finish progress

## Current phase
**Phase 0 — test loop built; waiting for owner test round R0.** Current GOAL.md uses manual iPhone testing through LiveContainer, with no Mac/simulator dependency. Built is distinct from owner-verified. Phase 0's exit is not met until the owner installs the separate test app and R0 screenshots/results are reviewed.

## Done — separate test app and Test Lab
- Prepared **My Workout Test 3.4.1 (53)**, bundle `com.myworkout.traininglog.test`; production identity/minimum stay `com.myworkout.traininglog` / iOS 17. Source configuration is copied to a dedicated build directory; production configuration is not temporarily edited.
- Debug-only test condition reaches app, Core and system targets, as verified from the evaluated Swift manifest. Release receives no test condition. Binary checks require Test Lab in the test executable and reject Lab/fixture markers in production Release.
- Isolated test database, preferences suite, protected credential directory and Keychain service. Database-open guard fails closed on a wrong test identity. Shared App Group access is disabled even for test App Intents, command notifications are namespaced and test intents are not discoverable. HTTP requests/native integrations are blocked. Canned Coach/food replies are labeled and contain no real provider calls.
- Test Lab loads six deterministic synthetic samples after confirmation: fresh, typical, active workout, three years, long names and failing network. It preserves test edits across relaunch rather than resetting automatically. It opens registered product routes with exact IDs and prerequisite validation; provides display/locale/direction and labeled state-component previews; records device/store/save/data-preparation timings; copies an allowlisted safe report.
- Lab route/report/canned-response logic and state enums live in platform-free Core types and are tested on Linux. Unknown custom nutrients in canned food responses stay null; every current nutrient ID is represented.
- Fixed a reproduced full-replacement slug collision: explicitly removed catalog definitions are deleted before inserts inside the existing deferred-FK transaction. The full sample cycle compares every saved workout/meal payload and checks relationships.

## Checks — local tests and builds
- **scripts/check.sh PASSED** against the final source. Evidence: `/home/user/Documents/ChatGPT/Gym App/docs/quality/evidence/check-20261127T102951Z`.
- **198 Swift tests passed**, including actual execution of the three-year codec/SQLite benchmark; **20 Python quality-tool tests passed**, including evaluated-manifest Debug-only isolation checks.
- Separate iPhone test Debug IPA and production Release IPA both built. Archive CRC, ARM64/SQLite linkage and all embedded ad-hoc SHA-256 code pages validate. Production has no tested Lab/fixture markers. These checks do not establish LiveContainer or rendered behavior.
- No source/unclassified warnings. The known Swift `--build-system native` deprecation is explicitly recorded in result.json.
- **18 opaque text-token contrast comparisons passed**. **288 source hints** identify possible fixed fonts, unlabeled icons, small targets and hard-coded text. They include false positives and are not UI/accessibility proof.
- Test IPA: `dist/MyWorkout-Test-R0-b53.ipa`; SHA-256 **1590cb07789701aa7133b60606ce0abe7c936c99337bbdb2a7903e7a995a44b2**. Complete test/production artifact facts are in `docs/quality/rounds/R0/ARTIFACT.json`.
- Existing retained `dist/MyWorkout-3.4.1.ipa` is unchanged: SHA-256 `c59c2efac65896be3f3b4b7f95c83a5783c4bea1789af07cdc78f7b7dae50114`.

## Checks — performance limits
- Latest host benchmark: 548 workouts, 9,864 working sets, 1,095 meals; two changed records and zero historical workout rows rewritten. See performance.json in the final evidence directory.
- Host validation/encoding and database work still exceed desired main-thread budgets; no product performance target or device frame rate is marked passed. Test Lab measures data preparation and actual logger-save/store timings, not scrolling frames. Owner observations/timings are pending.

## Earlier data-safety preparation preserved
Pre-existing work from the earlier code-level goal remains in the candidate: consistent pre-migration recovery copies including WAL, transactional schema setup, future/corrupt-database preservation, missing-table rejection, explicit recovery/retry/export controls, pure archive codec, conditional tracking writes with rollback/external-change invalidation, and off-main food-image preparation. It passed local tests/builds; related device/upgrade acceptance belongs to R1 and is not presumed passed.

## Independent source review
Source audit, license/reference comparison, ranked backlog, architecture notes and notices are prepared in `AUDIT.md`, `COMPARISON.md`, `BACKLOG.md`, `docs/ARCHITECTURE.md` and `THIRD_PARTY_NOTICES.md`. No copyleft implementation or protected reference asset was reused or included in the app/repository. Seven public reference images were inspected directly (five reference UIs plus a planning screen and a PUSH marketing panel); scoped observations/digests are in evidence/phase1/reference-images.json. Static reference images prove no runtime or accessibility behavior. Current screen/image findings must be reconciled with owner R0 screenshots before visual conclusions. Earlier simulator preparation is retained as historical unused tooling, not an active plan.

## Git
The new goal explicitly requests local commits on **finish/production**, superseding the earlier no-Git preference; see decision 004. Source/tool checkpoint: **db4003a**, preserving the earlier uncommitted app baseline plus the test loop. The owner's staged design-rule submodule metadata is preserved outside implementation commits. Nothing is pushed or published.

## Next — owner round R0
- Test sheet: `docs/quality/rounds/R0/TEST-SHEET.md`; **25 checks / 35–45 minutes**.
- Results: `docs/quality/rounds/R0/RESULTS.md`; screenshots: `docs/quality/rounds/R0/screenshots/`.
- Owner backs up the real app, installs My Workout Test separately, checks device/model/iOS/iPad availability, main screens, logging/relaunch, food input, display previews and diagnostics. Do not install the production-check artifact over real data.
- On receipt, inspect every screenshot, record owner PASS/FAIL/SKIP in QA_LOG.md, reproduce failures in tests where possible, fix them and request only failed/affected retests. SKIP stays unverified.

## Waiting / unverified
R0 owner installation, LiveContainer behavior, data-isolation confirmation, device timings, all requested screenshots and every device/UI/accessibility check are **NOT RUN**. R0's test loop and the permitted independent source review are prepared; work depending on the baseline must await results. Stay at most one round ahead. The full production goal is active and unachieved; later phase gates, real import samples, final release and R5 remain open.
