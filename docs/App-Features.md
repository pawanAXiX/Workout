# My Workout 3.0 Feature Guide

My Workout is a strength-training log built around a rotating program. Use **Today** to see what to train, **Cycle** to plan ahead, **History** to review past sessions, and **Insights** to track training and body measurements. Open **Settings** with the gear icon on Today.

The iPhone IPA supports iOS 17 and later. Its LiveContainer build stores workouts locally and supports the training, planning, measurement, and file features below. The Apple integrations at the end require a separately signed native build.

## Today and the training cycle

- See the active program, your current step on the cycle ring, and the session’s focus, exercises, working sets, and rep ranges. Today also shows when the gym is closed, a recovery day is due, or a workout has already been logged.
- Start a session, reopen an unfinished one, or open today’s completed workout or recovery record. Use the shortcuts to log body measurements or open the four-week view.
- Follow the cycle in order as you complete sessions. Missed workouts stay up next. The app allows one completed training session per calendar day.
- The built-in program runs Sunday through Friday with Saturday closed. With the default setting, the scheduled recovery step is skipped if it lands on the first day after a gym closure. Other scheduled recovery steps advance once their day passes.
- Take an extra rest day to pause the cycle or undo it that day. After a gap of at least two weeks, the app offers to resume at your current step or restart at step 1.
- Browse any session in **Cycle** without advancing the program. **Next four weeks** projects workouts, closures, and recovery days from a date you choose. Start the projection from your current step or from step 1. It assumes you train on the projected workout days.
- Start a deload week from Today or Settings. The program can prompt after a configurable six to eight weeks, with an option to defer the prompt for one week. New sessions started during the deload use about half the usual sets, rounded up. When a previous working weight is available for the same lift, the logger suggests about 80% of it.
- Open the built-in training guide for the cycle rules and guidance on warm-ups, rest, effort, progression, recovery, and optional core training.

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
- **Workout volume** charts weight multiplied by reps across recent workouts. Per-leg sets count both legs. Warm-ups are excluded, and deload workouts are visually distinguished.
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
| Workout history CSV | Set-by-set data for spreadsheets, including reps, load, reps in reserve, warm-up, good-form and deload flags, and prescribed set and rep targets. |
| Workout history JSON | Structured history with session prescriptions, logged sets, and recovery ratings when present. |
| Workout history PDF | A readable, dated summary of workouts and their logged sets. |
| Full backup JSON | Programs, cycle progress, workout history, any active session, body measurements, and stored training settings. Restoring this file replaces the local data after confirmation. |

Go to **Settings → Backups and exports** to save, share, or restore a full backup. Google Drive storage is manual in 3.0. Save or share the backup file to Drive, then select the downloaded JSON in **Restore full backup** when you need it. Automatic Google account sync is unavailable in this release.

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
