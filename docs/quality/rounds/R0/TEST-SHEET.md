# R0 — iPhone baseline and smoke test

**Time: 35–45 minutes. Status: BUILT, NOT DEVICE-VERIFIED.**

This is the first manual round. It establishes what the current screens actually look like and checks the isolated testing loop. Do not install the production-check IPA over your real app.

## Build and safety

- Install **My Workout Test**, version **3.4.1 (53)**, bundle `com.myworkout.traininglog.test`, using your usual LiveContainer import/re-sign workflow.
- IPA: `dist/MyWorkout-Test-R0-b53.ipa`.
- SHA-256: `1590cb07789701aa7133b60606ce0abe7c936c99337bbdb2a7903e7a995a44b2`.
- Local-check evidence: [ARTIFACT.json](ARTIFACT.json). The handover message repeats the hash.
- Before installation, open your existing **My Workout** → Profile → Data & files → Save full backup. Save it in Files as “My Workout before R0.json”; confirm the file exists and is not empty. Keep it private and do not import it during R0.
- Keep the real app installed. If LiveContainer offers to replace it instead of adding a separate **My Workout Test**, cancel and mark R0-01 FAIL. Do not delete either app's container to troubleshoot.
- Test samples replace only test-app data, after confirmation. Use samples only in this round. Do not enter real provider keys, sign in to accounts, enable native integrations or import personal records.
- Real HTTP requests are blocked in the test build. Coach/photo results are canned replies (or a local offline failure); food numbers do not describe the selected image. Camera/Photos/Files still exercise actual iPhone pickers.

## How to navigate and report

The test app opens Test Lab. Close it with **Done**. The **TEST DATA / Test Lab** bar returns to it from the main screens. Close any open sheet/logger first. In Test Lab, choose a Sample, then **Load Selected Sample**, then confirm. For direct routes, choose a Screen and **Open Selected Screen**. Names after `·` are stable route IDs.

Use light appearance and “Use iPhone setting” text size unless a check says otherwise. In iPhone Settings → Accessibility → Display & Text Size → Larger Text, leave your normal size for the baseline checks. Later preview controls affect this test app only; iPhone accessibility switches affect other apps too, so restore your settings afterward.

Write PASS, FAIL or SKIP and a short note beside each ID in [RESULTS.md](RESULTS.md), or send the IDs/results in chat. A SKIP stays unverified. For a failure, include what you tapped and the visible error. Do not include keys, chat from a real account, private backups or serial/IMEI numbers.

Save requested screenshots under `screenshots/` with the listed filenames, or attach them in chat with the check ID. Only synthetic test data should appear. I will inspect these screenshots; compiling the app does not verify their appearance.

## Checks

### R0-01 — Installation and isolation
**Open:** LiveContainer → My Workout Test. **Settings:** normal iPhone settings.
1. Import the test IPA as a separate app and launch it.
2. Confirm the displayed app is **My Workout Test**, with a **TEST DATA** bar and Test Lab.
**Expected:** the real My Workout remains separately installed. Stop if it would be replaced or the test identity/banner is missing. **Screenshot:** `R0-01-test-lab.png`.

### R0-02 — Device context
**Open:** iPhone Settings → General → About, then return to the test app.
**Steps:** write your model name, iOS version, whether you also have an iPad available, and LiveContainer version if known in RESULTS.md.
**Expected:** these fields are recorded as text. **No screenshot of About**; it contains identifiers we do not need.

### R0-03 — Fresh install state
**Open:** Test Lab. **Settings:** Appearance Light, Text size Use iPhone setting, Language Normal, State Actual.
**Steps:** load `fresh`; open `today`.
**Expected:** a usable starter plan and no invented saved history, meals, body measurements or chats. **Screenshot:** `R0-03-today-fresh.png`.

### R0-04 — Typical Today
**Open:** Test Lab → load `typical` → `today`.
**Expected:** sample training content and a clear workout start action, without a crash or endless loading. **Screenshot:** `R0-04-today.png`.

### R0-05 — Program
**Open:** Program tab with `typical` loaded.
**Steps:** inspect the workout plan; open and close one planned workout.
**Expected:** exercise/set/rep information is readable and Back/Done returns correctly. **Screenshot:** `R0-05-program.png` (main Program screen).

### R0-06 — History
**Open:** History tab, `typical`.
**Steps:** scroll, open one completed workout, then return.
**Expected:** saved workouts and their recorded sets are available. **Screenshot:** `R0-06-history.png` (main History screen).

### R0-07 — Progress
**Open:** Progress tab, `typical`.
**Steps:** open one chart/detail and return.
**Expected:** sample data appears with readable labels; no crash. Note any missing/overlapping content. **Screenshot:** `R0-07-progress.png`.

### R0-08 — Coach baseline
**Open:** Coach tab, `typical`.
**Steps:** read the seeded conversation and action card without applying it yet.
**Expected:** sample messages and explicit action controls; opening a card does not silently save a meal. **Screenshot:** `R0-08-coach.png`.

### R0-09 — Nutrition
**Open:** Test Lab → Screen `nutrition`, `typical`.
**Steps:** note today's total; tap Add, manually add a 100-calorie entry named “R0 snack”, then save.
**Expected:** one new entry and a total 100 calories higher; unknown nutrient values are not invented. **Screenshot:** `R0-09-nutrition.png` after saving.

### R0-10 — Profile
**Open:** Test Lab → Screen `profile`.
**Steps:** inspect measurements and the links; close without editing.
**Expected:** readable Profile and a way back. **Screenshot:** `R0-10-profile.png`.

### R0-11 — Settings
**Open:** Test Lab → Screen `settings`.
**Steps:** scroll through settings and return. Do not connect real services.
**Expected:** controls remain reachable and no account permission is required merely to inspect settings. **Screenshot:** `R0-11-settings.png`.

### R0-12 — Log a set and use rest controls
**Open:** Test Lab → load `active-workout` → Screen `workout`.
**Steps:** note a lift's logged set count; log one suggested set. Try +15s and −15s, then Skip/Done on the rest timer.
**Expected:** exactly one new set appears, with the entered reps/load; rest changes respond without losing the set. **Screenshot:** `R0-12-logger.png` after logging.

### R0-13 — Relaunch preserves the draft
**Open:** the active logger from R0-12.
**Steps:** leave the app using the usual LiveContainer/iPhone workflow, terminate the guest if your setup supports it, then reopen My Workout Test. Do not reload a sample. Close Test Lab and resume the workout.
**Expected:** the same active workout and newly logged set remain. If only backgrounding was possible, record that limitation instead of claiming a terminated-app test. **No screenshot unless it fails.**

### R0-14 — Finish early and inspect the recap
**Open:** the active logger → Finish workout.
**Steps:** read “Finishing early…” if shown; inspect the recap, then tap Save workout. Open the saved workout in History.
**Expected:** logged sets are kept, the active workout ends once, and History contains it. No need to fill every planned set. **Screenshot:** `R0-14-finish-recap.png` before Save workout.

### R0-15 — Canned Coach action requires explicit apply
**Open:** Coach using `typical` or `active-workout` sample data (reload if needed).
**Steps:** send “Suggest one sample meal.” Accept only the test provider's consent screen if shown; enter no API key. Read the canned reply/action. Check Nutrition before applying it, then explicitly apply/save the test meal and check again.
**Expected:** labeled local test reply; no meal added before your explicit action; one meal added afterward. No paid request or real account is needed. **No screenshot unless it fails.**

### R0-16 — Camera food input
**Open:** Nutrition → Add → Upload Food Photo, with `typical` loaded.
**Steps:** choose Take Photo; grant camera access if comfortable, photograph a harmless test object/food and use the photo. Tap Analyze Photo, inspect the canned result, then cancel without saving.
**Expected:** system camera/cancel flow works; preview is present; result says it is a canned test estimate; no nutrition entry is saved. If you deny access, record denial-path behavior and SKIP capture. **Screenshot:** `R0-16-food-camera.png` (preview only, no private scene).

### R0-17 — Photos input
**Open:** Add Nutrition → Upload Food Photo.
**Steps:** Choose from Photos; select a harmless image; inspect preview; cancel.
**Expected:** gallery selection and cancellation work without adding an entry. **No screenshot unless it fails.**

### R0-18 — Files input and review/save
**Open:** Add Nutrition → Upload Food Photo.
**Steps:** Choose from Files; select a harmless JPEG/PNG/HEIC saved in Files; Analyze Photo; inspect the returned fields; edit the label to “R0 photo sample”; explicitly Save.
**Expected:** image selection works and one reviewed entry is saved. Its canned 550-calorie value is test data, not a genuine estimate. **Screenshot:** `R0-18-food-review.png` before Save, showing the test-estimate explanation.

### R0-19 — Failing network
**Open:** Test Lab → load `failing-network` → Coach.
**Steps:** send “Hello”; wait for the local failure and try retry once if offered.
**Expected:** an understandable offline/error state and saved messages; no endless spinner or silent data loss. **Screenshot:** `R0-19-coach-offline.png`.

### R0-20 — Large data and timings
**Open:** Test Lab → load `three-years` → History, then Progress, then return to Test Lab.
**Steps:** scroll History, open/close one chart; tap Measure History, Charts and Export; copy the safe test report.
**Expected:** data remains usable and timings appear. Record noticeable freezes and their approximate duration; timings are evidence, not automatic performance PASS. Paste the safe report into RESULTS.md. **No extra screenshot unless it fails.**

### R0-21 — Dark appearance
**Open:** Test Lab → Appearance Dark → Screen `today`, `typical` or `three-years`.
**Expected:** all visible text/actions can be read and reached. Record overlap or low-contrast text as FAIL. **Screenshot:** `R0-21-today-dark.png`.

### R0-22 — Long names and largest text
**Open:** Test Lab → load `long-names` → Text size Largest accessibility text → Screen `cycle` (Program), Dark.
**Steps:** scroll the program and open a workout.
**Expected:** names and primary actions are usable; content can scroll without being trapped or covered. This is a baseline check, not a presumed pass. **Screenshot:** `R0-22-program-largest.png`.

### R0-23 — Language/direction preview
**Open:** Test Lab → Text size Use iPhone setting → Language preview Arabic / right-to-left → Screen `today`.
**Expected:** the long Arabic sample and direction/locale preview appear without crashing. Existing untranslated app labels may remain English; full localization is not claimed. **Screenshot:** `R0-23-rtl-preview.png`. Return Language to Normal afterward.

### R0-24 — Labeled state-component previews
**Open:** Test Lab → State component previews.
**Steps:** choose Empty → Show State Preview; return to the test app. Repeat Loading and Error.
**Expected:** each is clearly labeled as a Test Lab harness preview, with a working Return to Test App action. These do not prove every product screen has those states. **Screenshot:** `R0-24-state-error.png`.

### R0-25 — Safe report and real-data preservation
**Open:** Test Lab, then your separate real My Workout app.
**Steps:** copy the safe report and inspect it before sending. It should contain only build/device/settings, route/sample IDs, timings and error categories. Then confirm your real app still has the same recent workout and nutrition data as before R0.
**Expected:** no key/token, real record text, account, device name or arbitrary error message in the report; real app unchanged. Send RESULTS.md/report and the requested synthetic-data screenshots. **No screenshot of real records.**

## What happens next

I will inspect every provided screenshot, record your results in QA_LOG.md, fix reproduced failures and give only the failed/affected checks for retest. Skipped checks stay unverified. R1 will cover upgrades/regressions after R0; no design or production-complete claim is based on these builds alone.
