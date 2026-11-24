# Code map

| Key | Implementation |
| --- | --- |
| storage.sqlite | Sources/MyWorkout/WorkoutDatabase.swift — SQLiteWorkoutDatabase, CREATE TABLE records, keyed payload upserts, no schema-version column. |
| storage.swiftdata | Sources/MyWorkout/WorkoutDatabase.swift — StoredWorkoutRecord, SwiftDataWorkoutDatabase, ModelContainer. Additive JSON payload migration. |
| repo | Sources/MyWorkout/WorkoutDatabase.swift — WorkoutDatabase.read/write. Sources/MyWorkout/MyWorkoutApp.swift — WorkoutStore load/persist/commit. |
| program.model | Sources/WorkoutCore/Program.swift — Program, TrainingSession, Exercise, ProgramState in TrainingLog.swift. |
| program.builtin | Sources/WorkoutCore/TrainingPlan.swift — sessions, previousSessions, upgrade. Program.builtIn in Program.swift. |
| program.editor | Sources/MyWorkout/ProgramEditor.swift — ProgramEditor, StepEditor, ExerciseEditor. TrainingLog.saveProgram retains session snapshots. |
| cycle.advance | Sources/WorkoutCore/TrainingLog.swift — reconcile, advance, finish, movePointer, extraRest, resolveGap. |
| cycle.projection | Sources/WorkoutCore/TrainingLog.swift — project. Sources/MyWorkout/CycleViews.swift — ProjectionView. |
| today.view | Sources/MyWorkout/WorkoutHome.swift — today. |
| cycle.view | Sources/MyWorkout/WorkoutHome.swift — cycle. |
| logger.view | Sources/MyWorkout/WorkoutLogger.swift — WorkoutLogger, select, logSet, FinishWorkoutSheet. |
| logger.swap | Sources/MyWorkout/SwapExerciseView.swift — SwapExerciseView. TrainingLog.swap. |
| logger.core | TrainingLog.addCore and WorkoutLogger.optionalCore. Added exercises use Exercise.isOptional. |
| session.model | Sources/WorkoutCore/TrainingLog.swift — WorkoutEntry, WorkingSet, canAdvance. A completed training session blocks another that calendar day. |
| history.view | Sources/MyWorkout/WorkoutHome.swift — history, EntryDetail. |
| insights.view | Sources/MyWorkout/WorkoutInsights.swift — WorkoutInsights. Sources/WorkoutCore/Progression.swift — muscleTraining, records. WorkoutEntry.volume. |
| insights.e1rm | WorkingSet.estimatedMax in TrainingLog.swift — weight for one rep, otherwise weight * (1 + reps / 30). |
| muscle.vocab | Program.swift Muscle — Chest, Back, Shoulders, Biceps, Triceps, Quads, Hamstrings, Glutes, Calves. |
| body.metrics | TrainingLog.swift — BodyMetric, BodyMetricKind.parse. BodyMetricsView.swift — MeasureSheet. Progression.swift — saveMeasurements. |
| settings.view | Sources/MyWorkout/SettingsView.swift — SettingsView, programSection, exportSection. |
| export.* | Sources/MyWorkout/WorkoutExport.swift — json/csv/pdf. SettingsView.read restores JSON. Full backup encodes TrainingLog. |
| guide.view | WorkoutHome detail.guide, TrainingPlan.guide. |
| tabs | WorkoutHome.Tab — Today, Cycle, History, Insights. |
| state.settings | Program closedDays, skipRestAfterClosedDay, deloadEveryWeeks. TrainingLog notificationEnabled/healthEnabled. StoreIndex persists operational settings. |
| net | Sources/MyWorkout/CloudBackup.swift — CloudKit networking. No generic URLSession HTTP client. |
| concurrency | WorkoutStore is @MainActor @Observable. Shared domain uses Sendable value structs. Database access is synchronous on MainActor. |
| tests | Tests/WorkoutCoreTests/WorkoutCoreTests.swift — Swift Testing, fixed Kathmandu Calendar and day helpers. |

## CSV header

Date,Session,Exercise,Set,Reps,Weight kg,RIR,Warm-up,Good form,Deload,Prescribed sets,Rep min,Rep max

## Full backup root keys

formatVersion, healthEnabled, healthSynced, history, metrics, notificationEnabled, programs, record, selectedProgramID, states
