#if os(iOS)
import WorkoutCore
import SwiftUI

struct CycleRing: View {
    let step: Int
    let count: Int
    @ScaledMetric(relativeTo:.title2) private var diameter = 72.0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 2) {
            Text("\(step)").font(.title2.bold().monospacedDigit())
            Text("of \(count)").font(.caption2.weight(.semibold))
        }
        .foregroundStyle(Palette.heroText)
        .frame(width:diameter,height:diameter)
        .background {
            if reduceTransparency || contrast == .increased { Circle().fill(Palette.abyss) }
            else { Circle().fill(.ultraThinMaterial) }
        }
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
    @State private var previewDate: Date?
    @State private var previewFromFirst: Bool?
    @Environment(\.dismiss) private var dismiss
    @State private var pastDateAttempted = false
    @State private var selectedDay: Date?

    init(store: WorkoutStore, routeDate: Date? = nil, fromFirst: Bool? = nil) {
        self.store = store
        _previewDate = State(initialValue: routeDate)
        _previewFromFirst = State(initialValue: fromFirst)
    }

    var body: some View {
        let log = store.log
        let preferences = log.settings ?? ProjectionSettings()
        let start = previewDate ?? preferences.startDate(today: .now)
        let days = log.projectionPreview(start: previewDate, fromFirst: previewFromFirst)
        NavigationStack {
            List {
                Section {
                    Text("The projection assumes you complete each session on the listed day. Miss a workout and it stays up next.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                    DatePicker("Starting date", selection: Binding(
                        get: { max(Calendar.current.startOfDay(for: start), Calendar.current.startOfDay(for: .now)) },
                        set: { date in
                            pastDateAttempted = Calendar.current.startOfDay(for: date) < Calendar.current.startOfDay(for: .now)
                            previewDate = nil
                            store.update { $0.setProjection(date: date, fromFirst: preferences.fromFirst) }
                        }
                    ), in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                    Toggle("Project from step 1", isOn: Binding(
                        get: { previewFromFirst ?? preferences.fromFirst },
                        set: { first in
                            previewFromFirst = nil
                            store.update { log in
                                let savedDate = preferences.projectionStartDayKey.flatMap { DayKey.date(from: $0) }
                                log.setProjection(date: savedDate, fromFirst: first)
                            }
                        }
                    ))
                    if pastDateAttempted { Text("Start date can't be in the past.").font(.caption).foregroundStyle(Palette.muted) }
                    Button("Reset to today") {
                        previewDate = nil
                        previewFromFirst = nil
                        store.update { $0.setProjection(date: nil, fromFirst: false) }
                        pastDateAttempted = false
                    }
                }
                ForEach(0..<4, id: \.self) { week in
                    Section("Week \(week + 1)") {
                        ForEach(days.dropFirst(week * 7).prefix(7)) { day in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                                HStack(alignment: .firstTextBaseline) {
                                    Text(label(day.kind)).font(.subheadline.weight(.semibold))
                                    Spacer(minLength: 12)
                                    Button("Change") { selectedDay = day.date }
                                        .buttonStyle(.borderless)
                                        .disabled(!changeable(day))
                                        .accessibilityLabel("Change workout for \(day.date.formatted(date: .abbreviated, time: .omitted))")
                                }
                                if day.isOverridden {
                                    HStack {
                                        Text("Planned change").font(.caption).foregroundStyle(Palette.muted)
                                        Button("Clear") { store.update { $0.setOverride(on: day.date, step: nil) } }
                                            .font(.caption).buttonStyle(.borderless).disabled(log.active != nil)
                                    }
                                }
                            }
                            .swipeActions {
                                if changeable(day) { Button("Change") { selectedDay = day.date }.tint(Palette.accent) }
                                if day.isOverridden {
                                    Button("Clear", role: .destructive) { store.update { $0.setOverride(on: day.date, step: nil) } }
                                        .disabled(log.active != nil)
                                }
                            }
                        }
                    }
                }
            }
            .workoutFormSurface()
            .navigationTitle("Next four weeks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheet(isPresented: Binding(get: { selectedDay != nil }, set: { if !$0 { selectedDay = nil } })) {
            if let selectedDay { DayWorkoutPicker(store: store, date: selectedDay) }
        }
    }

    private func changeable(_ day: DayProjection) -> Bool {
        day.kind != .closed && store.log.canChangeWorkout(on: day.date)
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
