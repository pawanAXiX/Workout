# My Workout 3.1 Feature Guide

My Workout is a strength-training log built around a rotating program. Use **Today** to see what to train, **Cycle** to plan ahead, **History** to review past sessions, **Insights** to track training, nutrition and body measurements, and **Coach** for optional AI advice. Open **Settings** with the gear icon on Today.

The iPhone IPA supports iOS 17 and later. Its LiveContainer build stores workouts locally and supports the training, planning, measurement, and file features below. The Apple integrations at the end require a separately signed native build.

## Today and the training cycle

- See the active program, your current step on the cycle ring, and the session’s focus, exercises, working sets, and rep ranges. Today also shows when the gym is closed, a recovery day is due, or a workout has already been logged.
- Start a session, reopen an unfinished one, or open today’s completed workout or recovery record. Use the shortcuts to log body measurements or open the four-week view.
- Follow the cycle in order as you complete sessions. Missed workouts stay up next. The app allows one completed training session per calendar day.
- The built-in program runs Sunday through Friday with Saturday closed. With the default setting, the scheduled recovery step is skipped if it lands on the first day after a gym closure. Other scheduled recovery steps advance once their day passes.
- Take an extra rest day to pause the cycle or undo it that day. After a gap of at least two weeks, the app offers to resume at your current step or restart at step 1.
- Browse any session in **Cycle** without advancing the program. **Next four weeks** projects workouts, closures, and recovery days from a date you choose. Start the projection from your current step or from step 1. It assumes you train on the projected workout days.
- The projection starting date and “Project from step 1” setting save immediately and survive relaunch and full backups. Use **Reset to today** to return to the current cycle position.
- Use **Change workout** on Today or a future projection day to choose another workout or recovery step. The app shows **Changed from…** or **Planned change**, and offers Clear or **Back to program order**. Completing the selected workout continues from its successor. Closed days and completed training days cannot be changed. Finish or discard an active workout before changing a day. Switching programs clears planned changes.
- Start a deload week from Today or Settings. The program can prompt after a configurable six to eight weeks, with an option to defer the prompt for one week. New sessions started during the deload use about half the usual sets, rounded up. When a previous working weight is available for the same lift, the logger suggests about 80% of it.
- Open the built-in training guide for cycle rules and guidance on warm-ups, rest, effort, progression, recovery and optional core work. The searchable **Glossary** explains training terms, including RIR, e1RM and macros. Info buttons beside related controls open the same definitions.

### Built-in Strength and Size program

The version 3 program has 41 exercise prescriptions and 109 planned working sets per cycle.

| Step | Session | Working sets |
| --- | --- | ---: |
| 1 | Push A | 16 |
| 2 | Pull A | 13 |
| 3 | Legs A | 18 |
| 4 | Arms | 15 |
| 5 | Rest | 0 |
| 6 | Shoulders + Chest | 14 |
| 7 | Pull B | 16 |
| 8 | Legs B | 17 |

The version 3 update applies to the built-in template for future sessions. Keep the existing data container when replacing the IPA in LiveContainer to retain workout history, unfinished sessions, custom programs, and personalized prescriptions.

## Logging a workout

- Expand an exercise to see the prescription, completed sets, and the previous result for the set you’re about to log. Enter reps and an optional weight in kilograms, then tap the checkmark. Unilateral lifts can use a per-leg rep target.
- The logger prefills rep and weight suggestions from your recent training. It can suggest more reps at the same weight or a small weight increase when your previous sets reached the rep target with good form. Exercise history can follow a linked swap, with a prompt to choose a starting load for a different movement.
- Under **Set options**, mark a warm-up, record reps in reserve from 0 to 3+, and flag whether the set had good form. The app can suggest a warm-up ramp for compound lifts when it has an intended working weight. It also gives an effort cue when repeated sets reach failure.
- The rest timer starts between sets and uses the exercise’s configured rest time. The defaults are 2 minutes 30 seconds for compounds and 1 minute 15 seconds for isolation movements. Warm-up rest defaults to 1 minute. Add or subtract 15 seconds, skip the countdown, and enable completion notifications in Settings if iOS grants permission.
- Undo the last set on an exercise. Before you log a set for that exercise, search for a replacement or enter a custom one. Apply the swap to the current workout or to future sessions in the program.
- Add optional core work after logging a planned set. Choose Cable Crunch, Hanging Knee Raise, or both, for up to two sessions per cycle. Optional core adds to your log without changing the planned-set target.
- Use **Add exercise** during a workout to search the built-in catalog, your program and previously logged movements. Create a custom exercise with a category, muscles, per-leg option, rest time, sets and rep range. Catalog choices prefill these fields. Duplicate names are blocked.
- Extras appear immediately with the normal logging controls and rest timer. They survive closing the draft and count in history, volume, personal records and muscle coverage. They have an **Extra** tag and are included in file exports. They do not change the planned-set progress target or finish-early requirement.
- Enable **Also add to this program for future workouts** to append the movement to the current program step with three planned sets.
- Muscle captions appear below exercise names in the logger, Cycle details, History, Add exercise and swap results. Where a movement has no muscle information, **Set muscles** opens a muscle picker.
- Close the workout and return to it later, or discard the session to remove its draft and keep the same cycle step. After logging at least one planned working set, you can finish early and advance the cycle.
- When finishing, optionally rate energy and soreness on a five-point scale. Both ratings appear in the session’s history when supplied.

## Programs and exercise editing

- Create, duplicate, import, or switch programs in **Settings → Programs**. Finish or discard an active session before switching. Share a program as a JSON file to move it to another installation or share it with someone.
- Rename a program and choose gym closure days, the recovery-step skip rule, and the deload reminder interval.
- Add, remove, or reorder workout and rest steps. Edit a step’s title, focus, notes, and training variant.
- Add, remove, or reorder exercises. Set each lift’s name, working-set count, minimum and maximum reps, rest time, category, per-leg option, and muscle groups.
- Program edits apply to future workouts. Finished sessions and the current workout retain their saved prescriptions.

## History and training insights

- **History** shows completed workouts and logged recovery days, with totals for workouts and working sets. Open an entry to see its date, exercises, working sets and warm-ups, logged reps and loads, reps in reserve, and any recovery ratings.
- **Muscle coverage** compares planned sets and sessions with the work you’ve logged in the active cycle. It highlights groups trained in fewer than two sessions. A set can count toward more than one muscle group.
- **Training volume** switches between the last 20 workouts and last 12 recorded weeks. It totals weight × reps, counts both legs for unilateral work, excludes warm-ups and labels deload bars with **D**. Select a bar for its date and value. Bodyweight sets are counted separately from weighted volume.
- **Lift progress** lets you choose a logged lift and switch between estimated one-rep max and top working weight. Linked swaps follow exercise history. It uses weighted, good-form working sets from regular sessions and needs two qualifying workouts to show a trend.
- **Training consistency** shows sessions by week, including intervening weeks with no sessions. The dashed target comes from the program’s projected workouts in the next seven days.
- The muscle chart displays planned and logged sets side by side. **Body metrics** shows recent readings and change from the latest available reading at least seven days earlier. **Nutrition** shows daily calories, a seven-day average and recorded macros for the selected day. Empty histories display guidance.
- **Personal records** show your best estimated one-rep max for each lift, the underlying set, and the date. The app uses weighted working sets marked as good form from regular sessions and highlights records set in the latest regular workout.

## Body measurements

- Log weight in kilograms, waist in centimeters, and body fat as a percentage from **Today → Body metrics** or **Insights → Body metrics → Add**.
- Enter one measurement or save several together, for today or a past date. Decimal points, decimal commas, and local numerals are accepted. Saving an existing measurement for the same date updates that reading.
- Invalid values are flagged in the form. If saving fails, the form keeps your entries for correction or retry.
- View the latest reading, recent entries, and a separate trend chart for each measurement once it has enough data. Remove an individual entry from its menu.

## Files and backups

| Option | What it contains |
| --- | --- |
| Program JSON | The program and its settings for sharing or importing into My Workout. |
| Workout history CSV | Set-by-set data with reps, kg, RIR, warm-up, good-form, deload and extra flags, plus prescriptions. Import merges sessions, skips duplicate sets, previews counts and rejects invalid or conflicting rows without applying them. |
| Workout history JSON | Structured history with session prescriptions, logged sets, and recovery ratings when present. |
| Workout history PDF | A readable, dated summary of workouts and their logged sets. |
| Full backup JSON | Programs, cycle progress, history, active session, measurements, projection settings, planned day changes, nutrition, AI provider settings, privacy preferences and reference notes. Restore replaces local data after confirmation. API keys, Google credentials and chat conversations are excluded. |
| Nutrition CSV | Date, label, entry mode, calories and protein/carbs/fat grams. Export for spreadsheets; nutrition restores through Full backup. |

Go to **Settings → Backups and exports** to save, share or restore a full backup, export history or nutrition, or import History CSV. **File formats** documents every field, required and optional keys, date and number rules, and which formats can be restored. Its examples are generated with the real export encoders and can be copied or shared. History JSON and PDF are exports for reading; Full backup restores the complete dataset.

## Calories and macros

- Today’s **Calories** card shows the day’s total, recorded macros and progress toward an optional daily target.
- Add multiple meals or snacks per day, with an optional label and today’s or a past date. Choose **Calories only** or **Breakdown** with protein, carbs and fat in grams. Macro calories calculate live as 4 × protein + 4 × carbs + 9 × fat.
- Open the card to browse days, edit entries or swipe to delete. Set or clear the daily target in **Settings → Nutrition**.
- Decimal points, decimal commas and local numerals use the same parser as body measurements. Validation keeps invalid entries in the form for correction.
- Nutrition is stored locally and included in full backups and Google backups. Export **Nutrition CSV** for spreadsheet use.

## Google account backup

- Google backup uses your account’s private Drive app-data folder. It stores one full backup named `myworkout-backup.json`. The app remains usable while signed out.
- Add or edit your Google OAuth client ID and secret in **Settings → Google → Add Google credentials**. The secret is masked with a show/hide toggle. Values save on the device and do not require rebuilding. Follow [Google setup](Google-Setup.md) to create the client. Changing credentials signs out the current account and turns off automatic backup. Client credentials are excluded from exports and backups.
- Once configured, sign in from **Settings → Google** using the displayed device code. Copy the code, open Google’s verification page and approve access in a browser. Waiting, cancellation, expiry and errors are shown in the app.
- Use **Back up now** or **Restore from Google**. Restore displays the backup timestamp and asks before replacing local data. It validates the downloaded backup before offering replacement.
- Enable **Back up automatically** for changed data after finishing workouts or leaving the app. Uploads are throttled to at most one attempt every two minutes. Background uploads depend on the time iOS allows; the app retries scheduling on foreground use. Failed uploads show a retry action.
- Tokens refresh when needed. Expired authorization asks you to sign in again. **Sign out** removes local Google credentials and attempts to revoke authorization.

## AI Coach

- Add your own OpenAI, Anthropic Claude, Google Gemini, OpenRouter or custom OpenAI-compatible provider in **Settings → AI Coach**. Multiple configurations can be saved; one is active at a time.
- Enter a provider key, fetch and search models, use the model picker or paste a model ID manually, and test the connection. Model lists cache for 24 hours and can be refreshed. Supported providers have a public-catalog fallback if live listing fails. Invalid keys show a readable error.
- Keys are masked, with show/hide and replace controls. They stay in the iOS Keychain, or app-protected storage if Keychain is unavailable in LiveContainer. They are excluded from every export and backup. Restoring provider settings onto a new installation requires entering the keys again.
- The **Coach** tab includes a provider/model switcher, multiline input, starter questions, Markdown replies, Copy, a thinking indicator, Stop and Retry. New chat, Chat history and Clear chat manage local conversations. Up to 200 messages per conversation are retained; requests include the latest 20 non-error turns.
- First use requires consent for each provider. Without consent, no coaching request is sent. Four settings control sharing of workouts, body measurements, nutrition and the current program. Google identity, credentials, device identifiers and file paths are excluded from generated context. Text you type in chat or reference notes is sent to the selected provider.
- Context is rebuilt for each message: current program and cycle, up to eight recent training sessions, twelve recorded weeks, personal records, muscle coverage, thirty body readings and fourteen nutrition days, subject to your sharing choices. It is capped at 40,000 characters with older sections trimmed first.
- The Coach includes training knowledge and rules for factual, concise advice. You can add titled reference notes, up to 8,000 characters each and three enabled at once. Advice needs an internet connection and a working provider account/key.
- Chat history and provider consent stay local and are excluded from full backup files. Clearing a conversation removes it locally.

## Reviewing Coach suggestions

- A structured program suggestion appears as a card with its title, reason and proposed changes. Supported changes add, remove, replace, update or reorder exercises, or adjust the deload reminder interval.
- **Review & apply** shows the affected workouts before and after. **Apply to future workouts** saves the whole proposal in one local transaction. Active and completed sessions retain their prescriptions. Applying is blocked while a workout is active.
- Invalid suggestions show an explanation and **Ask the Coach to fix this**. Validation checks names, positions, numeric limits, muscle vocabulary and a final total of 1–30 working sets per workout.
- Dismiss proposals you do not want. Applied and dismissed states survive relaunch and prevent applying twice.
- **Undo** restores the previous program snapshot for the latest applied suggestion. It is blocked during an active workout or after a later program edit that would be overwritten.
- For sufficiently detailed prose advice without a usable change block, **Make this applyable** makes a separate conversion request. It attaches a validated proposal to the original message. It requires Program sharing and provider consent.

## Appearance and accessibility

- Follow the iPhone’s light or dark appearance.
- Use Apple Liquid Glass on iOS 26 and later for the floating tab bar, selected actions, and workout controls. Earlier iOS versions use standard surfaces.
- The interface includes scalable text, VoiceOver labels for key controls and charts, haptic feedback when supported, and accommodations for Reduce Motion and Reduce Transparency in the corresponding workout controls.

## Apple integrations for a native install

These integrations are part of the native Xcode configuration. They require the relevant Apple signing capabilities and device setup.

| Integration | What it provides |
| --- | --- |
| iCloud | Optional sync through the iCloud account signed into iOS. It covers programs, cycle progress, and workout history. You can sync on demand, restore, or delete the iCloud backup. Active drafts and body measurements are included in full file backups. |
| Apple Health | With permission, saves completed workouts as indoor traditional strength-training sessions. |
| Home Screen and Lock Screen widgets | Home Screen widgets show the next or active workout, cycle position, and last session. They can start or resume a workout and log the suggested set when offered. Lock Screen widgets show the workout and streak. |
| Live Activities and Dynamic Island | Show the active exercise, set number, and rest countdown. Tap to return to the session. Dynamic Island requires compatible iPhone hardware. |
| Control Center | Adds a Start workout control on iOS 18 and later. |
| Apple Watch | On a paired watch running watchOS 10 or later, see the current lift, set, and rest countdown. Start a workout or send sets with reps, optional load, and effort to the iPhone. Finish and save the workout on the iPhone. |

For installation, build commands, and Apple capability setup, see the [project README](../README.md).
