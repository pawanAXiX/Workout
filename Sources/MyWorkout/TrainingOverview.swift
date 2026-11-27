#if os(iOS)
import SwiftUI
import WorkoutCore

struct WeeklyTrainingStrip: View {
    let log: TrainingLog
    let date: Date
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        let summary = RollingTrainingSummary(log: log, date: date)
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { Text("Last 7 days").font(.headline); Spacer(); Text("\(summary.workouts) workouts").foregroundStyle(Palette.muted) }
                VStack(alignment: .leading) { Text("Last 7 days").font(.headline); Text("\(summary.workouts) workouts").foregroundStyle(Palette.muted) }
            }
            if !textSize.isAccessibilitySize {
                HStack(spacing: 4) {
                    ForEach(0..<7) { offset in
                        let day = Calendar.current.date(byAdding: .day, value: offset, to: summary.start) ?? date
                        let trained = summary.trainingDays.contains(DayKey.string(from: day))
                        VStack(spacing: 8) {
                            Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(Palette.muted)
                            Image(systemName: trained ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(trained ? Palette.accent : Palette.rule)
                        }.frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month().day())), \(trained ? "workout logged" : "no workout logged")")
                    }
                }
            } else {
                Text("Trained on \(summary.trainingDays.count) of the last 7 days.").font(.subheadline)
            }
        }
        .font(.subheadline)
        .padding(16)
        .background(Palette.surface, in: .rect(cornerRadius: 20))
    }
}

struct RollingWorkloadCard: View {
    let log: TrainingLog
    var date: Date = .now
    var compact = false
    @State private var expanded = false
    var body: some View {
        let summary = RollingTrainingSummary(log: log, date: date)
        let rows = summary.muscles.sorted { $0.sets == $1.sets ? $0.muscle.rawValue < $1.muscle.rawValue : $0.sets > $1.sets }
        let maximum = max(1, rows.map(\.sets).max() ?? 1)
        VStack(alignment: .leading, spacing: 16) {
            Label("Muscle workload", systemImage: "figure.strengthtraining.traditional")
                .font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
            Text("Last 7 days · \(summary.workingSets) working sets")
                .font(.subheadline).foregroundStyle(Palette.muted)
            if summary.workingSets == 0 {
                Text("Finish a workout to see where your training is going.").font(.subheadline)
            } else {
                ForEach(compact && !expanded ? Array(rows.prefix(4)) : rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        ViewThatFits(in: .horizontal) {
                            HStack { Text(row.muscle.rawValue); Spacer(); counts(row) }
                            VStack(alignment: .leading, spacing: 4) { Text(row.muscle.rawValue); counts(row) }
                        }
                        GeometryReader { proxy in
                            Capsule().fill(Palette.lilac)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Palette.accent)
                                        .frame(width: proxy.size.width * Double(row.sets) / Double(maximum))
                                }
                        }.frame(height: 6).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.muscle.rawValue), \(row.sets) sets in the last seven days, \(row.previousSets) in the previous seven days")
                }
                if compact {
                    Button(expanded ? "Show less" : "Show all muscle groups") { expanded.toggle() }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                Text("A working set can count toward several muscles. This measures training volume, not growth or recovery.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .font(.subheadline)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: .rect(cornerRadius: 20))
    }
    private func counts(_ row: MuscleWorkload) -> some View {
        Text("\(row.sets) sets · previously \(row.previousSets)")
            .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
    }
}
#endif
