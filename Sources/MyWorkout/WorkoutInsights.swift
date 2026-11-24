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
        let recent = Array(log.visibleHistory.filter { !$0.session.isRest }.suffix(16))
        let records = log.records()
        Group {
            Text("Training insights").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
            BodyMetricsView(store: store).insightPanel()
            VStack(alignment: .leading, spacing: 12) {
                Text("Muscle coverage").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                Picker("Muscle coverage", selection: $showActual) {
                    Text("Plan").tag(false)
                    Text("Logged this cycle").tag(true)
                }.pickerStyle(.segmented)
                let count = muscles.filter { $0.sessions >= 2 }.count
                Text("\(count) of \(muscles.count) muscle groups trained in at least two sessions.")
                    .font(.subheadline.weight(.semibold))
                Chart(muscles) { muscle in
                    BarMark(x: .value("Working sets", muscle.sets), y: .value("Muscle", muscle.muscle.rawValue))
                        .cornerRadius(4)
                        .foregroundStyle(muscle.sessions >= 2 ? Palette.ink : Palette.peach)
                        .accessibilityLabel(muscle.muscle.rawValue)
                        .accessibilityValue("\(muscle.sets) working sets in \(muscle.sessions) sessions")
                }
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

            VStack(alignment: .leading, spacing: 12) {
                Text("Workout volume").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                if recent.contains(where: { $0.volume > 0 }) {
                    Chart(recent) { entry in
                        BarMark(x: .value("Date", entry.started, unit: .day),
                                y: .value("Volume in kg", entry.volume))
                            .foregroundStyle(entry.isDeload ? Palette.lilac : Palette.ink)
                            .cornerRadius(4)
                            .accessibilityLabel(entry.session.name)
                            .accessibilityValue("\(entry.volume.formatted()) kilograms")
                    }
                    .frame(height: 155)
                    Text("Weight × reps across working sets. Warm-ups are excluded.")
                        .font(.caption).foregroundStyle(Palette.muted)
                } else {
                    Text("Log a working set with weight to start seeing volume.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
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
