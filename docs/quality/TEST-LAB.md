# iPhone Test Lab

Current workflow: manual iPhone rounds under GOAL.md. There is no Mac/simulator dependency. Old simulator preparation is retained only as historical, unused tooling; it is not the active verification plan.

## Build and isolation

Run `scripts/check.sh`. It runs Python and Swift tests, secret-format scanning, calculated opaque text-token contrast, source hints, a separate Debug test build and the production Release build. It checks completion/failure/warning logs and validates both IPA archives, bundle identities, SQLite linkage and embedded ad-hoc code-page hashes. Unknown/source warnings fail; an explicitly identified Swift tool deprecation is recorded separately. Source findings are hints, not UI verification.

The script copies Sources/Resources/Tests and Package.swift to `.build/iphone-test-source`, then changes only that copy's xtool/Info configuration. The opt-in `MYWORKOUT_TEST_BUILD=1` defines `WORKOUT_TEST` only in Debug. Production Release never receives it, even if the variable was accidentally set. Production is also built with it explicitly off. The final verifier requires Test Lab markers in the test executable and rejects those and QA fixture markers in the production executable.

Test identity: **My Workout Test**, `com.myworkout.traininglog.test`, current test build 53. Production keeps `com.myworkout.traininglog`, version/build 3.4.1 (52) during this intermediate work. A new final production release number comes at R5; do not install the intermediate production-check IPA over real data.

Additional isolation covers a fixed test UserDefaults suite, separate Application Support and protected-credential folders, a separate Keychain service, and a database-open guard requiring the test bundle ID. Native services are disabled both in code and test Info.plist. The shared system module receives the Debug-only test condition too: its App Group directory is unavailable, notifications are namespaced and test App Intents are not discoverable. Even invoking a test intent cannot read or enqueue into the production shared container. The production database and credentials retain their original names. Neither source preparation nor tests read a customer's app container.

All URLSessionHTTPClient requests throw offline in the test target. An HTTP/HTTPS URLProtocol blocker covers additional in-process sessions. Coach uses a local canned client; failing-network throws locally. Web video playback is replaced with offline content. System camera/gallery/Files permission and selection still use the actual iPhone. No real account, provider key or paid provider is needed. Explicit external links remain user-directed; R0 does not require opening them or enabling accounts.

## Controls and scope

Test Lab opens at launch and is reachable through the TEST DATA bar after closing sheets/logger. It loads six synthetic fixtures only after a specific replacement confirmation. Changes persist in the separate test database across relaunch; the fixture is not silently reloaded each launch. Direct routes use the production navigation validator and exact fixture record IDs; missing prerequisites give an explanation and suggested sample.

Appearance, Dynamic Type and locale/direction previews use SwiftUI settings. Long-text/Arabic samples are labeled previews, not a claim that all existing product text is localized. Increase Contrast, Reduce Transparency, Reduce Motion, Bold Text and assistive technologies remain real iPhone settings. The state-component harness previews are labeled; actual empty History/Nutrition are exercised with fresh data. Dedicated product loading/error states remain source-audit work where absent.

startup measures store startup. save is the last app commit duration; setSave is captured by the actual logger set-save path. History, charts and export measurements run real domain preparation off the main actor and do not mutate records. These timings do not measure scroll frame rate, first rendered frame or certify product performance budgets. R0 also asks the owner to note visible stalls.

The safe report has an allowlisted platform-free schema: build, hardware model identifier, iOS, tracked route/sample ID, display/accessibility settings, timing numbers and a capped list of error enums. It has no record, chat, provider/account, credential, arbitrary error-text or personal device-name field. The report refers to the last tracked route, which can be copied after returning from the tested screen. System settings are sampled when copying.

## Handover

The script retains `dist/MyWorkout-Test-R0-b53.ipa` and writes `docs/quality/rounds/R0/ARTIFACT.json`; this includes SHA-256 and exact evidence paths. `TEST-SHEET.md` and `RESULTS.md` cover 25 checks, about 35–45 minutes. Device results and screenshots are NOT RUN until provided and inspected. Only failed/affected checks are repeated after fixes. Every UI status distinguishes built from owner-verified.

For later rounds, use e.g. `MYWORKOUT_TEST_ROUND=R1 MYWORKOUT_TEST_BUILD_NUMBER=54 scripts/check.sh`. Keep at most one round ahead and preserve earlier result sheets/artifact records. Never overwrite an owner's results with a regenerated empty template.
