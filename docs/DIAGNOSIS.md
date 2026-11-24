# Initial diagnosis

## Projection preferences

Sources/MyWorkout/CycleViews.swift declares the start date and start mode as local @State properties in ProjectionView. They reset when the sheet is recreated. StoreIndex and TrainingLog have no persisted projection preferences.

## Insights

Sources/MyWorkout/WorkoutInsights.swift charts the last 16 workout entries directly with day-granularity x values. Multiple workouts on the same date can overlap. There is no weekly aggregation, workout selection callout, per-exercise trend, or consistency chart.

Sources/WorkoutCore/TrainingLog.swift computes volume from working sets and doubles per-leg reps. Missing weights contribute zero. Warm-ups and deleted sets are excluded through workingSets. These calculations agree with the feature guide.

Sources/WorkoutCore/Progression.swift excludes deload sessions and requires good form for estimated maximum records. These rules agree with the feature guide.

WorkoutInsights distinguishes deload with color alone and lacks an explicit pattern or label. BodyMetricsView uses an automatic nonzero axis but has no explicit five-percent padding or seven-day change. No shipped sample chart series were found.
