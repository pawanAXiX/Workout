#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

private struct ChartSeries: Sendable {
    var workouts: [VolumePoint] = []
    var weeks: [WeekVolume] = []
    var lifts: [InsightsCalculator.LiftOption] = []
    var selectedID: UUID?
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
    @State private var lift: UUID?
    @State private var data = ChartSeries()
    @State private var loadedKey: String?
    @State private var selectedDate: Date?

    init(log: TrainingLog, section: CoachInsight? = nil, lift: String = "",
         strengthMetric: CoachStrengthMetric = .estimatedMax, selectedDate: Date? = nil) {
        self.log = log
        self.section = section
        _weekly = State(initialValue: section == .weeklyVolume)
        _topWeight = State(initialValue: strengthMetric == .topWeight)
        _lift = State(initialValue: lift.isEmpty ? nil : (try? CoachInsights.selectedOption(lift, log: log))?.id)
        _selectedDate = State(initialValue: selectedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if section == nil || section == .workoutVolume || section == .weeklyVolume { volume }
            if section == nil || section == .liftProgress { liftProgress }
            if section == nil || section == .trainingConsistency { consistency }
        }
        .task(id: seriesKey) {
            let key = seriesKey
            if TrainingChartCache.key == key, let cached = TrainingChartCache.series {
                data = cached
                loadedKey = key
                return
            }
            let selectedLift = lift
            let result = await Task.detached(priority: .userInitiated) {
                let options = InsightsCalculator.liftOptions(log.visibleHistory, definitions: log.exerciseDefinitions ?? [])
                let selected = options.first { $0.id == selectedLift } ?? options.first
                let target = InsightsCalculator.projectedWeeklySessions(log, from: .now)
                return ChartSeries(workouts: Array(InsightsCalculator.volumePerWorkout(log.visibleHistory).suffix(20)),
                                   weeks: Array(InsightsCalculator.volumePerWeek(log.visibleHistory).suffix(12)),
                                   lifts: options, selectedID: selected?.id,
                                   progress: selected.map { InsightsCalculator.exerciseProgress(log.visibleHistory, exerciseName: $0.name, exerciseID: $0.id) } ?? [],
                                   target: target > 0 ? target : nil)
            }.value
            guard !Task.isCancelled else { return }
            TrainingChartCache.key = key
            TrainingChartCache.series = result
            data = result
            loadedKey = key
        }
    }

    private var seriesKey: String {
        "\(log.record.id)-\(log.selectedProgramID)-\(log.record.updatedAt.timeIntervalSinceReferenceDate)-\(DayKey.string(from: .now))-\(lift?.uuidString ?? "first")"
    }

    private var loading: Bool { loadedKey != seriesKey }

    private var volume: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Training volume").font(Palette.title(.title2))
                GlossaryInfo(id: "volume")
            }
            Text("Working weight × reps. Both legs count for unilateral lifts.")
                .font(.caption).foregroundStyle(Palette.muted)
            Picker("Volume period", selection: $weekly) {
                Text("Per workout").tag(false)
                Text("Per week").tag(true)
            }.workoutAdaptivePicker()
            if loading {
                ProgressView("Calculating training volume…")
            } else if data.workouts.isEmpty {
                Text("Log a weighted workout to see training volume.").font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart {
                    if weekly {
                        ForEach(data.weeks) { week in
                            BarMark(x: .value("Week", week.date, unit: .weekOfYear), y: .value("kg", week.kg))
                                .foregroundStyle(week.deloadSessions > 0 ? Palette.comparison : Palette.ink)
                                .annotation(position: .top) { if week.deloadSessions > 0 { Text("D").font(.caption2) } }
                        }
                    } else {
                        ForEach(data.workouts) { point in
                            BarMark(x: .value("Workout", point.date), y: .value("kg", point.kg), width: .ratio(0.65))
                                .foregroundStyle(point.isDeload ? Palette.comparison : Palette.ink)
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Lift progress").font(Palette.title(.title2))
                    GlossaryInfo(id: "e1rm")
                }
                Text("Your strongest good-form working sets from regular workouts.")
                    .font(.caption).foregroundStyle(Palette.muted)
                if let selectedID = data.selectedID {
                    Picker("Exercise", selection: Binding(get: { data.selectedID ?? selectedID }, set: { lift = $0 })) {
                        ForEach(data.lifts) { option in Text(option.name).tag(option.id) }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: 44)
                    Picker("Strength metric", selection: $topWeight) {
                        Text("Estimated 1RM").tag(false)
                        Text("Top weight").tag(true)
                    }.workoutAdaptivePicker()
                }
            }
            if !loading, let latest = data.progress.last {
                let selectedName = data.lifts.first(where: { $0.id == data.selectedID })?.name
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(topWeight ? "TOP LOAD" : "ESTIMATED 1RM")
                                .font(.caption.weight(.semibold)).tracking(0.7)
                                .foregroundStyle(Palette.glow)
                            Text("\((topWeight ? latest.topWeight : latest.estimatedMax).formatted(.number.precision(.fractionLength(0...1)))) kg")
                                .font(.largeTitle.bold()).monospacedDigit()
                                .foregroundStyle(Palette.heroText)
                        }
                        Spacer(minLength: 8)
                        PlateProgressMark(completed: min(data.progress.count, 5), total: 5,
                                          tint: Palette.action,
                                          track: Palette.heroText.opacity(0.28),
                                          bar: Palette.heroText.opacity(0.45))
                    }
                    if let selectedName {
                        Text(selectedName).font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.heroText)
                    }
                    Text("Last logged \(latest.date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(Palette.heroText.opacity(0.82))
                    if data.progress.count > 1, let previous = data.progress.dropLast().last {
                        let change = (topWeight ? latest.topWeight - previous.topWeight : latest.estimatedMax - previous.estimatedMax)
                        Text("\(change.formatted(.number.sign(strategy: .always()).precision(.fractionLength(0...1)))) kg vs previous session")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.glow)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.hero, in: .rect(cornerRadius: Palette.panelRadius))
                .accessibilityElement(children: .combine)
            }
            if loading {
                ProgressView("Calculating lift progress…").chartPanel()
            } else if data.progress.count < 2 {
                Text("Log this lift in at least 2 workouts to see a trend.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .chartPanel()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(topWeight ? "Load trend" : "Estimated strength trend").font(.headline)
                        Spacer(minLength: 8)
                        Text("\(data.progress.count) sessions")
                            .font(.caption).foregroundStyle(Palette.muted).monospacedDigit()
                    }
                    Chart(data.progress) { point in
                        AreaMark(x: .value("Date", point.date), y: .value("kg", topWeight ? point.topWeight : point.estimatedMax))
                            .foregroundStyle(Palette.peach)
                            .accessibilityHidden(true)
                        LineMark(x: .value("Date", point.date), y: .value("kg", topWeight ? point.topWeight : point.estimatedMax))
                            .foregroundStyle(Palette.ink)
                        PointMark(x: .value("Date", point.date), y: .value("kg", topWeight ? point.topWeight : point.estimatedMax))
                            .foregroundStyle(Palette.accent)
                            .accessibilityLabel(point.date.formatted(date: .abbreviated, time: .omitted))
                            .accessibilityValue("\((topWeight ? point.topWeight : point.estimatedMax).formatted()) kilograms")
                    }
                    .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Lift progress", summary: "Good-form working sets from regular sessions.", unit: "kg",
                        points: data.progress.map { .init(label: $0.date.formatted(date: .abbreviated, time: .omitted), value: topWeight ? $0.topWeight : $0.estimatedMax) }))
                    .frame(height: 160)
                    .chartYAxisLabel("kg")
                    .accessibilityLabel("Strength trend for \(data.lifts.first(where: { $0.id == data.selectedID })?.name ?? "exercise"). \(data.progress.count) workouts.")
                }
                .chartPanel()
            }
            if !loading, !data.progress.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent sessions")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    ForEach(Array(data.progress.suffix(3).reversed().enumerated()), id: \.offset) { index, point in
                        if index > 0 { Divider().overlay(Palette.rule).accessibilityHidden(true) }
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                Text(point.date, format: .dateTime.day().month(.abbreviated))
                                    .foregroundStyle(Palette.muted)
                                Spacer()
                                Text("\(point.topWeight.formatted(.number.precision(.fractionLength(0...2)))) kg × \(point.reps)")
                                    .monospacedDigit().fontWeight(.semibold)
                            }
                            VStack(alignment: .leading) {
                                Text(point.date, format: .dateTime.day().month(.abbreviated))
                                    .foregroundStyle(Palette.muted)
                                Text("\(point.topWeight.formatted(.number.precision(.fractionLength(0...2)))) kg × \(point.reps)").monospacedDigit()
                            }
                        }
                        .font(.subheadline)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .chartPanel()
            }
        }
    }

    private var consistency: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Training consistency").font(Palette.title(.title2))
            Text("Completed workouts per calendar week. Dashed line: projected workouts in the next seven days.").font(.caption).foregroundStyle(Palette.muted)
            if loading {
                ProgressView("Calculating consistency…")
            } else if data.weeks.isEmpty {
                Text("Finish a workout to see your training frequency.").font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart {
                    ForEach(data.weeks) { week in
                        BarMark(x: .value("Week", week.date, unit: .weekOfYear), y: .value("Sessions", week.sessions))
                            .foregroundStyle(Palette.ink)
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
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: 16))
    }
}
#endif
