#if os(iOS)
import SwiftUI
import WorkoutCore

struct WeeklyTrainingStrip: View {
    let log: TrainingLog
    let date: Date
    var calendarWeek = false
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        let todayStart = calendar.startOfDay(for: date)
        let rollingStart = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        let start = calendarWeek ? (calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? rollingStart) : rollingStart
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let trainedDays = Set(log.visibleHistory.compactMap { entry -> Date? in
            guard !entry.session.isRest, entry.started >= start, entry.started <= date,
                  let completed = entry.completed, completed <= date else { return nil }
            return calendar.startOfDay(for: entry.started)
        })
        let countLabel = trainedDays.count == 1 ? "1 training day" : "\(trainedDays.count) training days"
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { Text(calendarWeek ? "This week" : "Last 7 days").font(.headline); Spacer(); Text(countLabel).foregroundStyle(Palette.muted) }
                VStack(alignment: .leading) { Text(calendarWeek ? "This week" : "Last 7 days").font(.headline); Text(countLabel).foregroundStyle(Palette.muted) }
            }
            if !textSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    ForEach(0..<7) { offset in
                        let day = calendar.date(byAdding: .day, value: offset, to: start) ?? date
                        let trained = trainedDays.contains(calendar.startOfDay(for: day))
                        let today = calendar.isDate(day, inSameDayAs: date)
                        VStack(spacing: 8) {
                            Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(Palette.muted)
                            Group {
                                if trained { Image(systemName: "checkmark").font(.subheadline.bold()) }
                                else { Text(day.formatted(.dateTime.day())).font(.caption.monospacedDigit()) }
                            }
                            .frame(width: 32, height: 32)
                            .foregroundStyle(trained ? Palette.heroText : today ? Palette.actionInk : Palette.muted)
                            .background(trained ? Palette.hero : today ? Palette.action : Color.clear, in: .circle)
                            .overlay { if today { Circle().strokeBorder(trained ? Palette.action : Palette.accent, lineWidth: 2) } }
                        }.frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month().day())), \(today ? "today, " : "")\(trained ? "workout logged" : day > date ? "upcoming" : "no workout logged")")
                    }
                }
                dayList(days, trained: trainedDays)
                }
            } else {
                dayList(days, trained: trainedDays)
            }
        }
        .font(.subheadline)
        .padding(.vertical, 4)
    }

    private func dayList(_ days: [Date], trained: Set<Date>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(days, id: \.self) { day in
                let done = trained.contains(calendar.startOfDay(for: day))
                let current = calendar.isDate(day, inSameDayAs: date)
                Label {
                    Text(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) + (current ? " · Today" : "") + (done ? " · Trained" : ""))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(done ? Palette.accent : Palette.muted).accessibilityHidden(true)
                }
            }
        }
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
            Text("\(summary.workingSets) working sets in the last 7 days")
                .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.muted)
            if summary.workingSets == 0 {
                Text("Finish a workout to see working sets by muscle group.").font(.subheadline)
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
        .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
    }
    private func counts(_ row: MuscleWorkload) -> some View {
        Text("\(row.sets) sets, previously \(row.previousSets)")
            .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
    }
}
#endif
