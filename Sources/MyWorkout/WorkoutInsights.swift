#if os(iOS)
import SwiftUI
import WorkoutCore

struct WorkoutInsights: View {
    let store: WorkoutStore
    var date: Date = .now
    var resetRequest: UUID?
    var openProfile: (() -> Void)? = nil
    let goToToday: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selection: Section?
    @State private var showNutritionLog = false

    private enum Section: String, CaseIterable, Identifiable {
        case training = "Training", strength = "Strength", muscles = "Muscles"
        case measurements = "Measurements", nutrition = "Nutrition"

        var id: Self { self }
        var symbol: String {
            switch self {
            case .training: "chart.bar"
            case .strength: "dumbbell"
            case .muscles: "figure.strengthtraining.traditional"
            case .measurements: "ruler"
            case .nutrition: "fork.knife"
            }
        }
        var summary: String {
            switch self {
            case .training: "Consistency and weighted volume"
            case .strength: "Lift trends and personal records"
            case .muscles: "Program health, workload and recovery"
            case .measurements: "Body trends and readings"
            case .nutrition: "Calories and macro trends"
            }
        }
    }

    var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    overview.navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 480)
                } detail: {
                    if let selection { detail(selection) }
                    else { ContentUnavailableView("Select a progress category", systemImage: "chart.bar") }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    overview
                        .navigationDestination(item: $selection) { detail($0) }
                }
            }
        }
        .onChange(of: resetRequest) { _, _ in selection = nil }
        .sheet(isPresented: $showNutritionLog) {
            NutritionDayView(store: store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var overview: some View {
        Page {
            if store.log.visibleHistory.allSatisfy(\.session.isRest) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Finish a workout to see training trends.").foregroundStyle(Palette.muted)
                    Button("Go to Today", action: goToToday).buttonStyle(OutlineAction())
                }
            } else {
                if sizeClass != .regular {
                    TrainingCharts(log: store.log, section: .liftProgress)
                }
                WeeklyProgressCard(store: store, date: date)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: Palette.panelRadius)
                            .strokeBorder(Palette.rule, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
            }
            WorkoutSettingsGroup("Explore progress") {
                ForEach(Section.allCases) { category in
                    Button {
                        selection = category
                    } label: {
                        WorkoutSettingsRow(category.rawValue, symbol: category.symbol, detail: category.summary)
                    }
                    .accessibilityAddTraits(sizeClass == .regular && selection == category ? .isSelected : [])
                    if category != Section.allCases.last { WorkoutSettingsDivider() }
                }
            }
            if store.log.activeProvider != nil { CoachAssist(store: store, title: "Review progress with Coach",
                        prompt: "Review my recent training volume, lift progress, consistency and personal records. Identify one or two evidence-based next steps. Distinguish missing data from stalled progress and ask before editing my program.") }
        }
        .navigationTitle("Progress")
        .toolbar {
            if let openProfile {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: openProfile) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Palette.ink)
                            .frame(minWidth: 46, minHeight: 46)
                            .background(Palette.surface, in: .circle)
                            .overlay {
                                Circle().strokeBorder(Palette.rule, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Profile and settings")
                }
            }
        }
    }

    private func detail(_ category: Section) -> some View {
        Page {
            switch category {
            case .training:
                WeeklyProgressCard(store: store, date: date, showsPreviousPeriod: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: Palette.panelRadius)
                            .strokeBorder(Palette.rule, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                TrainingCharts(log: store.log, section: .weeklyVolume)
                TrainingCharts(log: store.log, section: .trainingConsistency)
            case .strength:
                TrainingCharts(log: store.log, section: .liftProgress)
                PersonalRecordsPanel(records: store.log.records()).insightPanel()
            case .muscles:
                ProgramHealthMapView(log: store.log, date: date).insightPanel()
                DisclosureGroup("Compare all programs") {
                    RollingWorkloadCard(log: store.log, date: date).padding(.top, 12)
                }.font(.headline)
                DisclosureGroup("Compare this cycle with the plan") {
                    MuscleCoveragePanel(log: store.log).insightPanel().padding(.top, 12)
                }.font(.headline)
            case .measurements:
                BodyMetricsView(store: store)
            case .nutrition:
                NutritionInsights(store: store).insightPanel()
                Button("Open Nutrition Log") { showNutritionLog = true }
                    .buttonStyle(OutlineAction())
            }
        }
        .id(category)
        .navigationTitle(category.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeeklyProgressCard: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    let store: WorkoutStore
    let date: Date
    var showsPreviousPeriod = false

    var body: some View {
        let summary = WeeklyProgressSummary(log: store.log, date: date, calendar: calendar)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Last 7 days").font(Palette.title(.title3)).accessibilityAddTraits(.isHeader)
                Text(dateLabel(summary.current))
                    .font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
                WorkoutSummaryStrip(items: [
                    .init(label: "Workouts", value: summary.current.workouts.formatted()),
                    .init(label: "Working sets", value: summary.current.workingSets.formatted()),
                    .init(label: "Weighted volume", value: summary.current.weightedVolumeKg.map {
                        "\($0.formatted(.number.precision(.fractionLength(0...1)))) kg"
                    } ?? "Not logged")
                ])
                .padding(.vertical, 6)
                if summary.current.weightedVolumeKg != nil, summary.current.weightedSets < summary.current.workingSets {
                    Text("Volume from \(summary.current.weightedSets) of \(summary.current.workingSets) sets")
                        .font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
                }
            }
            if summary.current.workouts > 0, summary.previous.workouts > 0 {
                comparison(summary)
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }

            if showsPreviousPeriod {
                Divider().overlay(Palette.rule).accessibilityHidden(true)
                period("Previous 7 days", summary.previous)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func comparison(_ summary: WeeklyProgressSummary) -> some View {
        let workoutChange = summary.current.workouts - summary.previous.workouts
        let setChange = summary.current.workingSets - summary.previous.workingSets
        switch workoutChange {
        case 1: Text("You logged one more workout.")
        case -1: Text("You logged one fewer workout.")
        case 2...: Text("You logged \(workoutChange) more workouts.")
        case ...(-2): Text("You logged \(-workoutChange) fewer workouts.")
        default:
            switch setChange {
            case 1: Text("You logged the same number of workouts and one more working set.")
            case -1: Text("You logged the same number of workouts and one fewer working set.")
            case 2...: Text("You logged the same number of workouts and \(setChange) more working sets.")
            case ...(-2): Text("You logged the same number of workouts and \(-setChange) fewer working sets.")
            default: Text("You logged the same number of workouts and working sets.")
            }
        }
    }

    private func dateLabel(_ totals: WeeklyProgressSummary.Period) -> String {
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .year().month(.abbreviated).day()
        return style.format(totals.dates.lowerBound..<totals.dates.upperBound)
    }

    private func period(_ title: LocalizedStringKey, _ totals: WeeklyProgressSummary.Period) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(dateLabel(totals))
                .font(.caption).foregroundStyle(Palette.muted)

            if totals.workouts == 0 {
                Text("No completed workouts logged.").foregroundStyle(Palette.muted)
            } else {
                Text(totals.workouts == 1 ? "1 workout" : "\(totals.workouts) workouts")
                Text(totals.workingSets == 1 ? "1 working set" : "\(totals.workingSets) working sets")
                if let volume = totals.weightedVolumeKg {
                    let number = volume.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                    Text("\(number) kg weighted volume")
                        .accessibilityLabel("\(number) kilograms of weighted volume")
                    if totals.weightedSets < totals.workingSets {
                        Text("From \(totals.weightedSets) of \(totals.workingSets) sets")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }
                } else {
                    Text("No weighted volume logged.").foregroundStyle(Palette.muted)
                }
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

}

struct WorkoutInsightDetail: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let insight: CoachInsight
    let lift: String?
    let metric: CoachStrengthMetric
    let day: Date?

    var body: some View {
        NavigationStack {
            Page {
                switch insight {
                case .workoutVolume, .weeklyVolume, .liftProgress, .trainingConsistency:
                    TrainingCharts(log: store.log, section: insight, lift: lift ?? "", strengthMetric: metric, selectedDate: day)
                case .muscleWorkload:
                    RollingWorkloadCard(log: store.log, date: (try? CoachAction.workloadEndDate(day: day)) ?? .now)
                case .muscleCoverage:
                    MuscleCoveragePanel(log: store.log).insightPanel()
                case .personalRecords:
                    let selected = lift.flatMap { (try? CoachInsights.selectedOption($0, log: store.log))?.id }
                    PersonalRecordsPanel(records: store.log.records().filter { lift == nil || $0.exerciseID == selected })
                        .insightPanel()
                case .nutritionTrend:
                    NutritionInsights(store: store, endingOn: day).insightPanel()
                }
            }
            .navigationTitle(insight.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct PersonalRecordsPanel: View {
    let records: [PersonalRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Personal records").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
            if records.isEmpty {
                Text("Weighted working sets with good form appear here.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            ForEach(records) { record in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(record.exercise).font(.subheadline.bold())
                        Spacer()
                        if record.isLatestBest { Image(systemName: "trophy.fill").accessibilityLabel("New personal record") }
                    }
                    Text("\(record.estimatedMax.formatted(.number.precision(.fractionLength(1)))) kg estimated 1RM")
                        .font(.subheadline.monospacedDigit())
                    Text("\(setSummary(record.set)) · \(record.date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct MuscleCoveragePanel: View {
    let log: TrainingLog
    @ScaledMetric(relativeTo: .caption) private var labelWidth = 50.0

    var body: some View {
        let planned = log.muscleTraining(actual: false)
        let logged = log.muscleTraining(actual: true)
        let maximum = max(1, (planned + logged).map(\.sets).max() ?? 1)
        let count = logged.filter { $0.sessions >= 2 }.count

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Muscle coverage", systemImage: "figure.strengthtraining.traditional")
                    .font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                GlossaryInfo(id: "coverage")
            }
            Text(logged.isEmpty
                 ? "Finish a workout in this cycle to compare logged sets with the plan."
                 : "\(count) of \(logged.count) groups trained in at least two sessions this cycle.")
                .font(.subheadline).foregroundStyle(Palette.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legend }
                VStack(alignment: .leading, spacing: 8) { legend }
            }
            .font(.caption.weight(.semibold))
            Text("Working sets on a shared scale. A set can train several groups.")
                .font(.caption).foregroundStyle(Palette.muted)
            ForEach(planned) { plan in
                if let actual = logged.first(where: { $0.muscle == plan.muscle }) {
                    Divider()
                    VStack(alignment: .leading, spacing: 7) {
                        ViewThatFits(in: .horizontal) {
                            HStack { Text(plan.muscle.rawValue).bold(); Spacer(minLength: 12); sessionLabel(actual.sessions) }
                            VStack(alignment: .leading, spacing: 4) { Text(plan.muscle.rawValue).bold(); sessionLabel(actual.sessions) }
                        }
                        bar("Planned", sets: plan.sets, maximum: maximum, color: Palette.comparison)
                        bar("Logged", sets: actual.sets, maximum: maximum, color: Palette.accent)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(plan.muscle.rawValue), \(plan.sets) planned sets, \(actual.sets) logged sets in \(actual.sessions) sessions")
                }
            }
        }
    }

    private var legend: some View {
        Group {
            Label("Planned per cycle", systemImage: "calendar").foregroundStyle(Palette.muted)
            Label("Logged this cycle", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.accent)
        }
    }

    private func sessionLabel(_ count: Int) -> some View {
        Label(count == 1 ? "1 session" : "\(count) sessions",
              systemImage: count >= 2 ? "checkmark.circle.fill" : "circle.dashed")
            .font(.caption.weight(.medium))
            .foregroundStyle(count >= 2 ? Palette.accent : Palette.muted)
            .fixedSize()
    }

    private func bar(_ name: String, sets: Int, maximum: Int, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(name).foregroundStyle(Palette.muted).frame(width: labelWidth, alignment: .leading)
            GeometryReader { proxy in
                Capsule().fill(Palette.paper)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: proxy.size.width * CGFloat(sets) / CGFloat(maximum))
                    }
            }.frame(height: 8)
            Text(sets, format: .number).monospacedDigit().frame(width: labelWidth * 0.65, alignment: .trailing)
        }
        .font(.caption)
    }
}

private extension View {
    func insightPanel() -> some View {
        self.padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
    }
}
#endif
