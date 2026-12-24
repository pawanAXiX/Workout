#if os(iOS)
import SwiftUI
import WorkoutCore

struct ProgramHealthMapView: View {
    let log: TrainingLog
    let date: Date
    var body: some View {
        let map = ProgramHealthMap(log: log, date: date)
        let maxSets = max(1, map.groups.map { max($0.loggedSets, $0.previousSets) }.max() ?? 1)
        VStack(alignment: .leading, spacing: 14) {
            Text("Program health map").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
            Text(log.program.name).font(.headline)
            Text("\(map.workouts) completed workouts · \(map.days) training days in the last 7 days")
                .font(.subheadline).foregroundStyle(Palette.muted)
            LabeledContent("Energy", value: rating(map.energy, previous: map.previousEnergy, count: map.energyCount))
            LabeledContent("Soreness", value: rating(map.soreness, previous: map.previousSoreness, count: map.sorenessCount))
            Text("Ratings come from your check-ins. Compare the last 7 days with the previous 7 days below.")
                .font(.caption).foregroundStyle(Palette.muted)
            ForEach(map.groups) { group in
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text(group.muscle.rawValue).font(.headline)
                    Text("\(group.loggedSets) sets in \(group.loggedSessions) sessions")
                        .font(.subheadline.weight(.medium)).monospacedDigit()
                    comparisonBar(group.loggedSets, maximum: maxSets, color: Palette.accent)
                    comparisonBar(group.previousSets, maximum: maxSets, color: Palette.comparison)
                    Text("Previous 7 days · \(group.previousSets) sets")
                        .font(.footnote).foregroundStyle(Palette.muted)
                    Text(group.plannedSets == 0 ? "No required sets in this plan" : "Per cycle · \(group.plannedSets) planned sets in \(group.plannedSessions) sessions")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }.accessibilityElement(children: .combine)
            }
        }
    }
    private func comparisonBar(_ count: Int, maximum: Int, color: Color) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.insetSurface)
                Capsule().fill(color).frame(width: proxy.size.width * CGFloat(count) / CGFloat(maximum))
            }
        }.frame(height: 6).accessibilityHidden(true)
    }

    private func rating(_ current: Double?, previous: Double?, count: Int) -> String {
        guard let current else { return "No check-ins" }
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        return "\(current.formatted(format))/5 · \(count) ratings" + (previous.map { " · prior \($0.formatted(format))" } ?? "")
    }
}
#endif
