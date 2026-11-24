#if os(iOS)
import WorkoutCore
import SwiftUI

struct CycleRing: View {
    let step: Int
    let count: Int

    var body: some View {
        VStack(spacing: 2) {
            Text("\(step)").font(.title2.bold().monospacedDigit())
            Text("of \(count)").font(.caption2.weight(.semibold))
        }
        .foregroundStyle(Palette.heroText)
        .frame(width: 72, height: 72)
        .background(.ultraThinMaterial, in: .circle)
        .overlay {
            Circle().strokeBorder(Palette.glow.opacity(0.26), lineWidth: 3)
            Circle().trim(from: 0, to: CGFloat(step) / CGFloat(max(1, count)))
                .stroke(Palette.glow, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step) of \(count)")
    }
}

struct ProjectionView: View {
    let store: WorkoutStore
    @State private var pastDateAttempted = false
    @State private var selectedDay: Date?

    var body: some View {
        let log = store.log
        let preferences = log.settings ?? ProjectionSettings()
        let days = log.projection(today: .now)
        Page {
            SheetHeader(title: "Next four weeks")
            Text("The projection assumes you complete each session on the listed day. Miss a workout and it stays up next.")
                .font(.subheadline).foregroundStyle(Palette.muted)
            DatePicker("Starting date", selection: Binding(
                get: { preferences.startDate(today: .now) },
                set: { date in
                    pastDateAttempted = Calendar.current.startOfDay(for: date) < Calendar.current.startOfDay(for: .now)
                    store.update { $0.setProjection(date: date, fromFirst: preferences.fromFirst) }
                }
            ), in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
            Toggle("Project from step 1", isOn: Binding(
                get: { preferences.fromFirst },
                set: { first in
                    store.update { log in
                        let savedDate = preferences.projectionStartDayKey.flatMap { DayKey.date(from: $0) }
                        log.setProjection(date: savedDate, fromFirst: first)
                    }
                }
            )).font(.subheadline)
            if pastDateAttempted { Text("Start date can't be in the past.").font(.caption).foregroundStyle(Palette.muted) }
            Button("Reset to today") {
                store.update { $0.setProjection(date: nil, fromFirst: false) }
                pastDateAttempted = false
            }
            ForEach(0..<4, id: \.self) { week in
                VStack(alignment: .leading, spacing: 9) {
                    Text("Week \(week + 1)").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(days.dropFirst(week * 7).prefix(7)) { day in
                        HStack(alignment: .firstTextBaseline) {
                            Text(day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .font(.subheadline.monospacedDigit())
                            Spacer(minLength: 12)
                            Text(label(day.kind)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.trailing)
                            if day.kind != .closed && day.date >= Calendar.current.startOfDay(for: .now) {
                                Button("Change") { selectedDay = day.date }.font(.caption)
                                    .accessibilityLabel("Change workout for \(day.date.formatted(date: .abbreviated, time: .omitted))")
                            }
                        }
                        .foregroundStyle(day.kind == .closed ? Palette.muted : Palette.ink)
                        .swipeActions {
                            if day.kind != .closed && day.date >= Calendar.current.startOfDay(for: .now) {
                                Button("Change") { selectedDay = day.date }
                            }
                        }
                        if day.isOverridden {
                            HStack {
                                Text("Planned change").font(.caption).foregroundStyle(Palette.muted)
                                Button("Clear") { store.update { $0.setOverride(on: day.date, step: nil) } }.font(.caption)
                            }
                        }
                    }
                }
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: .rect(cornerRadius: 16))
            }
        }
        .sheet(isPresented: Binding(get: { selectedDay != nil }, set: { if !$0 { selectedDay = nil } })) {
            if let selectedDay { DayWorkoutPicker(store: store, date: selectedDay) }
        }
    }

    private func label(_ kind: ProjectedDay) -> String {
        switch kind {
        case .closed: "Gym closed"
        case .extraRest: "Extra rest"
        case let .step(index): store.log.program.steps[index].name
        }
    }
}
#endif
