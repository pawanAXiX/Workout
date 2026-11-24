#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

struct WorkoutInsights: View {
    let store: WorkoutStore
    @State private var showActual = false
    var body: some View {
        let log = store.log
        let muscles = log.muscleTraining(actual: showActual)
        let records = log.records()
        Group {
            Text("Training insights").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
            TrainingCharts(log: log)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Muscle coverage").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                    GlossaryInfo(id: "coverage")
                }
                Picker("Muscle coverage", selection: $showActual) {
                    Text("Plan").tag(false)
                    Text("Logged this cycle").tag(true)
                }.pickerStyle(.segmented)
                let count = muscles.filter { $0.sessions >= 2 }.count
                Text("\(count) of \(muscles.count) muscle groups trained in at least two sessions.")
                    .font(.subheadline.weight(.semibold))
                let planned = log.muscleTraining(actual: false)
                let logged = log.muscleTraining(actual: true)
                Chart {
                    ForEach(planned) { muscle in
                        BarMark(x: .value("Sets", muscle.sets), y: .value("Muscle", muscle.muscle.rawValue))
                            .position(by: .value("Series", "Planned")).foregroundStyle(Palette.lilac)
                    }
                    ForEach(logged) { muscle in
                        BarMark(x: .value("Sets", muscle.sets), y: .value("Muscle", muscle.muscle.rawValue))
                            .position(by: .value("Series", "Logged"))
                            .foregroundStyle(muscle.sessions >= 2 ? Palette.accent : Palette.peach)
                        .accessibilityLabel(muscle.muscle.rawValue)
                        .accessibilityValue("\(muscle.sets) working sets in \(muscle.sessions) sessions")
                    }
                }
                .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Muscle coverage", summary: "Planned and logged working sets in this cycle.", unit: "sets",
                    points: planned.map { .init(label: $0.muscle.rawValue + " planned", value: Double($0.sets)) }
                        + logged.map { .init(label: $0.muscle.rawValue + " logged", value: Double($0.sets)) }))
                .accessibilityLabel("Planned and logged muscle coverage for the current cycle.")
                .frame(height: 240)
                Text("Warm bars mark groups with fewer than two sessions. One set can count toward several muscle groups.")
                    .font(.caption).foregroundStyle(Palette.muted)
                let under = muscles.filter { $0.sessions < 2 }.map { $0.muscle.rawValue }
                if !under.isEmpty {
                    Text("Fewer than two sessions: \(under.joined(separator: ", ")).")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }
            .insightPanel()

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
            .insightPanel()
            BodyMetricsView(store: store).insightPanel()
            NutritionInsights(store: store).insightPanel()
        }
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
