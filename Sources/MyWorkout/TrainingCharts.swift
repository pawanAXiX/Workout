#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

private struct ChartSeries: Sendable {
    var workouts: [VolumePoint] = []
    var weeks: [WeekVolume] = []
    var liftNames: [String] = []
    var progress: [ProgressPoint] = []
    var target: Int?
}

@MainActor
private enum TrainingChartCache {
    static var key: String?
    static var series: ChartSeries?
}

struct TrainingCharts: View {
    let log: TrainingLog
    let section: CoachInsight?
    @State private var weekly: Bool
    @State private var topWeight = false
    @State private var lift = ""
    @State private var data = ChartSeries()
    @State private var loading = false
    @State private var selectedDate: Date?

    init(log: TrainingLog, section: CoachInsight? = nil, lift: String = "",
         strengthMetric: CoachStrengthMetric = .estimatedMax, selectedDate: Date? = nil) {
        self.log = log
        self.section = section
        _weekly = State(initialValue: section == .weeklyVolume)
        _topWeight = State(initialValue: strengthMetric == .topWeight)
        _lift = State(initialValue: lift)
        _selectedDate = State(initialValue: selectedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if section == nil || section == .workoutVolume || section == .weeklyVolume { volume }
            if section == nil || section == .liftProgress { liftProgress }
            if section == nil || section == .trainingConsistency { consistency }
        }
        .task(id: "\(log.record.updatedAt.timeIntervalSinceReferenceDate)-\(lift)") {
            let key = "\(log.record.updatedAt.timeIntervalSinceReferenceDate)-\(lift)"
            if TrainingChartCache.key == key, let cached = TrainingChartCache.series { data = cached; return }
            let delay = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { loading = true }
            }
            let selectedLift = lift
            let result = await Task.detached(priority: .userInitiated) {
                let names = InsightsCalculator.liftNames(log.visibleHistory, definitions: log.exerciseDefinitions ?? [])
                let target = InsightsCalculator.projectedWeeklySessions(log, from: .now)
                return ChartSeries(workouts: Array(InsightsCalculator.volumePerWorkout(log.visibleHistory).suffix(20)),
                                   weeks: Array(InsightsCalculator.volumePerWeek(log.visibleHistory).suffix(12)),
                                   liftNames: names,
                                   progress: InsightsCalculator.exerciseProgress(log.visibleHistory, exerciseName: selectedLift.isEmpty ? names.first ?? "" : selectedLift,
                                       exerciseID: log.definition(matching: selectedLift.isEmpty ? names.first ?? "" : selectedLift)?.id),
                                   target: target > 0 ? target : nil)
            }.value
            delay.cancel()
            guard !Task.isCancelled else { return }
            TrainingChartCache.key = key
            TrainingChartCache.series = result
            data = result
            loading = false
        }
    }

    private var volume: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Training volume").font(Palette.title(.title2))
                GlossaryInfo(id: "volume")
                if loading { ProgressView() }
            }
            Text("Working weight × reps. Both legs count for unilateral lifts.")
                .font(.caption).foregroundStyle(Palette.muted)
            Picker("Volume period", selection: $weekly) {
                Text("Per workout").tag(false)
                Text("Per week").tag(true)
            }.workoutAdaptivePicker()
            if data.workouts.isEmpty {
                Text("Log a weighted workout to see training volume.").font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart {
                    if weekly {
                        ForEach(data.weeks) { week in
                            BarMark(x: .value("Week", week.date, unit: .weekOfYear), y: .value("kg", week.kg))
                                .foregroundStyle(week.deloadSessions > 0 ? Palette.lilac : Palette.accent)
                                .annotation(position: .top) { if week.deloadSessions > 0 { Text("D").font(.caption2) } }
                        }
                    } else {
                        ForEach(data.workouts) { point in
                            BarMark(x: .value("Workout", point.date), y: .value("kg", point.kg), width: .ratio(0.65))
                                .foregroundStyle(point.isDeload ? Palette.lilac : Palette.accent)
                                .annotation(position: .top) { if point.isDeload { Text("D").font(.caption2) } }
                        }
                    }
                }
                .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Training volume", summary: "Warm-ups excluded. Deloads labelled D.", unit: "kg",
                    points: weekly ? data.weeks.map { .init(label: $0.date.formatted(date: .abbreviated, time: .omitted), value: $0.kg) }
                        : data.workouts.map { .init(label: $0.date.formatted(date: .abbreviated, time: .omitted), value: $0.kg) }))
                .chartYAxisLabel("kg")
                .chartXSelection(value: $selectedDate)
                .frame(height: 180)
                .accessibilityLabel("Training volume. \(data.workouts.count) recent workouts. D labels mark deload training.")
                if let selectedDate {
                    if weekly, let point = data.weeks.min(by: { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }) {
                        Text("\(point.date.formatted(date: .abbreviated, time: .omitted)): \(point.kg.formatted()) kg")
                            .font(.caption.monospacedDigit())
                    } else if let point = data.workouts.min(by: { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }) {
                        Text("\(point.date.formatted(date: .abbreviated, time: .omitted)): \(point.kg.formatted()) kg; \(point.bodyweightSets) bodyweight sets")
                            .font(.caption.monospacedDigit())
                    }
                }
            }
        }
        .chartPanel()
    }

    private var liftProgress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Lift progress").font(Palette.title(.title2))
                GlossaryInfo(id: "e1rm")
            }
            Text("Your strongest good-form working sets from regular workouts.")
                .font(.caption).foregroundStyle(Palette.muted)
            if !data.liftNames.isEmpty {
                Picker("Exercise", selection: $lift) {
                    Text(data.liftNames.first ?? "").tag("")
                    ForEach(data.liftNames, id: \.self) { Text($0).tag($0) }
                }
                Picker("Strength metric", selection: $topWeight) {
                    Text("Estimated 1RM").tag(false)
                    Text("Top weight").tag(true)
                }.workoutAdaptivePicker()
            }
            if data.progress.count < 2 {
                Text("Log this lift in at least 2 workouts to see a trend.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart(data.progress) { point in
                    LineMark(x: .value("Date", point.date), y: .value("kg", topWeight ? point.topWeight : point.estimatedMax))
                        .foregroundStyle(Palette.accent)
                    PointMark(x: .value("Date", point.date), y: .value("kg", topWeight ? point.topWeight : point.estimatedMax))
                        .foregroundStyle(Palette.accent)
                        .accessibilityLabel(point.date.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue("\((topWeight ? point.topWeight : point.estimatedMax).formatted()) kilograms")
                }
                .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Lift progress", summary: "Good-form working sets from regular sessions.", unit: "kg",
                    points: data.progress.map { .init(label: $0.date.formatted(date: .abbreviated, time: .omitted), value: topWeight ? $0.topWeight : $0.estimatedMax) }))
                .frame(height: 160)
                .chartYAxisLabel("kg")
                .accessibilityLabel("Strength trend for \(lift.isEmpty ? data.liftNames.first ?? "exercise" : lift). \(data.progress.count) workouts.")
            }
        }.chartPanel()
    }

    private var consistency: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Training consistency").font(Palette.title(.title2))
            Text("Completed workouts per calendar week. Dashed line: projected workouts in the next seven days.").font(.caption).foregroundStyle(Palette.muted)
            if data.weeks.isEmpty {
                Text("Finish a workout to see your training frequency.").font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart {
                    ForEach(data.weeks) { week in
                        BarMark(x: .value("Week", week.date, unit: .weekOfYear), y: .value("Sessions", week.sessions))
                            .foregroundStyle(Palette.accent)
                    }
                    if let target = data.target {
                        RuleMark(y: .value("Projected weekly target", target))
                            .foregroundStyle(Palette.muted).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Training consistency", summary: "Sessions per week. Target follows the next seven days of your program.", unit: "sessions",
                    points: data.weeks.map { .init(label: $0.date.formatted(date: .abbreviated, time: .omitted), value: Double($0.sessions)) }))
                .frame(height: 125)
                .accessibilityLabel("Training consistency. \(data.weeks.reduce(0) { $0 + $1.sessions }) workouts across \(data.weeks.count) weeks.")
            }
        }.chartPanel()
    }
}

extension View {
    func chartPanel() -> some View {
        padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: 16))
    }
}
#endif
