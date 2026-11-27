#if os(iOS)
import SwiftUI
import WorkoutCore

struct WorkoutInsights: View {
    let store: WorkoutStore
    var body: some View {
        let log = store.log
        let records = log.records()
        Group {
            Text("Your progress").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
            CoachAssist(store:store,title:"Explain my progress",prompt:"Review my recent training volume, lift progress, consistency and personal records. Identify one or two evidence-based next steps. Distinguish missing data from stalled progress and ask before editing my program.")
            RollingWorkloadCard(log: log)
            TrainingCharts(log: log)
            MuscleCoveragePanel(log: log).insightPanel()

            PersonalRecordsPanel(records: records).insightPanel()
            ProfileMeasurementsLink(store:store)
            NutritionInsights(store: store).insightPanel()
        }
    }
}

struct WorkoutInsightDetail: View {
    let store: WorkoutStore
    let insight: CoachInsight
    let lift: String?
    let metric: CoachStrengthMetric
    let day: Date?

    var body: some View {
        Page {
            SheetHeader(title: insight.title)
            switch insight {
            case .workoutVolume, .weeklyVolume, .liftProgress, .trainingConsistency:
                TrainingCharts(log: store.log, section: insight, lift: lift ?? "", strengthMetric: metric, selectedDate: day)
            case .muscleWorkload:
                RollingWorkloadCard(log: store.log, date: (try? CoachAction.workloadEndDate(day: day)) ?? .now)
            case .muscleCoverage:
                MuscleCoveragePanel(log: store.log).insightPanel()
            case .personalRecords:
                let selected = lift.map(Exercise.key)
                PersonalRecordsPanel(records: store.log.records().filter { selected == nil || Exercise.key($0.exercise) == selected })
                    .insightPanel()
            case .nutritionTrend:
                NutritionInsights(store: store, endingOn: day).insightPanel()
            }
        }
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
            Text("\(count) of \(logged.count) groups trained in at least two sessions this cycle.")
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
            .background(Palette.surface, in: .rect(cornerRadius: 16))
    }
}
#endif
