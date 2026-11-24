#if os(iOS)
import WorkoutCore
import SwiftUI

struct WorkoutHome: View {
    private enum Tab: String, CaseIterable {
        case today = "Today", cycle = "Cycle", history = "History", insights = "Insights", coach = "Coach"

        var icon: String {
            switch self {
            case .today: "dumbbell"
            case .cycle: "arrow.triangle.2.circlepath"
            case .history: "clock.arrow.circlepath"
            case .insights: "chart.bar.xaxis"
            case .coach: "bubble.left.and.bubble.right"
            }
        }
    }

    private enum Detail: Identifiable {
        case session(TrainingSession), entry(WorkoutEntry), guide, settings, projection, measurements

        var id: String {
            switch self {
            case let .session(session): "plan-\(session.id)"
            case let .entry(entry): entry.id.uuidString
            case .guide: "guide"
            case .settings: "settings"
            case .projection: "projection"
            case .measurements: "measurements"
            }
        }
    }

    let store: WorkoutStore
    @State private var tab = Tab.today
    @State private var detail: Detail?
    @State private var showWorkout = false
    @State private var confirmGap = false
    @State private var savedMeasurement = 0
    @State private var changeWorkout = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            Group {
                if tab == .coach { CoachView(store: store) }
                else { Page {
                switch tab {
                case .today: today(now)
                case .cycle: cycle(now)
                case .history: history
                case .insights: WorkoutInsights(store: store)
                case .coach: EmptyView()
                }
                } }
            }
            .id(tab)
            .onChange(of: Calendar.current.startOfDay(for: now)) { _, _ in store.refresh() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
        .onOpenURL { url in
            guard url.scheme == "myworkout" else { return }
            switch url.host {
            case "start":
                tab = .today
                if store.log.active == nil { store.update { $0.advance(on: .now) } }
                showWorkout = store.log.active != nil
            case "session":
                tab = .today
                showWorkout = store.log.active != nil
            default: break
            }
        }
        .onChange(of: store.openLogger) { _, open in
            if open && store.log.active != nil {
                tab = .today
                showWorkout = true
                store.openLogger = false
            }
        }
        .confirmationDialog("Return to training", isPresented: $confirmGap, titleVisibility: .visible) {
            Button("Resume where I left off") { resolveGap(restart: false) }
            Button("Restart at step 1") { resolveGap(restart: true) }
        } message: {
            Text("It’s been at least two weeks since your last workout in this program.")
        }
        .sheet(isPresented: $changeWorkout) { DayWorkoutPicker(store: store, date: .now) }
        .fullScreenCover(isPresented: $showWorkout) {
            WorkoutLogger(store: store)
        }
        .sheet(item: $detail) { item in
            switch item {
            case let .session(session):
                Page {
                    SheetHeader(title: session.name)
                    Text(session.focus).foregroundStyle(Palette.muted)
                    prescription(session)
                }
            case let .entry(entry):
                EntryDetail(entry: entry, store: store)
            case .settings: SettingsView(store: store)
            case .projection: ProjectionView(store: store)
            case .measurements: MeasureSheet(store: store) { savedMeasurement += 1 }
            case .guide:
                Page {
                    SheetHeader(title: "Training guide")
                    Text("Not sure what a word means? See the Glossary at the bottom.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                    ForEach(TrainingPlan.guide.indices, id: \.self) { index in
                        let (title, text) = TrainingPlan.guide[index]
                        VStack(alignment: .leading, spacing: 7) {
                            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                            Text(text).font(.subheadline).foregroundStyle(Palette.muted)
                        }
                    }
                    GlossaryView()
                }
            }
        }
    }

    private var tabBar: some View {
        GlassDock {
            HStack(spacing: 5) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button {
                        tab = item
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 17, weight: tab == item ? .bold : .medium))
                                .accessibilityHidden(true)
                            Text(item.rawValue).font(.caption2.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 49)
                        .padding(.horizontal, 3)
                        .background(tab == item ? Palette.lilac.opacity(0.85) : Color.clear, in: .capsule)
                        .foregroundStyle(tab == item ? Palette.ink : Palette.muted)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(5)
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func today(_ date: Date) -> some View {
        let log = store.log
        let program = log.program
        let closed = log.isClosed(on: date)
        let paused = log.isPaused(on: date)
        let completed = log.entry(on: date)
        let step = log.active?.step ?? completed?.step ?? log.resolvedStep(on: date)
        let session = log.active?.session ?? completed?.session ?? program.steps[step]
        let nextTrainingDay = log.project(from: date, days: 14).first {
            if case let .step(index) = $0.kind { return !program.steps[index].isRest }
            return false
        }
        let nextLift = nextTrainingDay.flatMap { day -> TrainingSession? in
            if case let .step(index) = day.kind { return program.steps[index] }
            return nil
        }
        let recovery = log.active == nil && (closed || paused || session.isRest)

        return Group {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.muted)
                    Text("My Workout").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Button {
                    detail = .settings
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .workoutGlassControl()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }

            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(log.active != nil ? "In progress" : (completed != nil ? "Logged today" : program.name))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.glow)
                        Text(recovery ? (closed ? "Gym closed" : (paused ? "Extra rest day" : "Recovery day")) : session.name)
                            .font(Palette.title(.largeTitle))
                            .accessibilityAddTraits(.isHeader)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(recovery ? "Up next: \(nextLift?.name ?? "Training")" : session.focus)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.heroText.opacity(0.89))
                    }
                    Spacer(minLength: 5)
                    CycleRing(step: min(step, program.steps.count - 1) + 1, count: program.steps.count)
                }

                if log.active != nil {
                    Button("Resume workout", systemImage: "play.fill") { showWorkout = true }
                        .buttonStyle(HeroActionStyle())
                } else if let completed {
                    Button(completed.session.isRest ? "View recovery log" : "View logged workout",
                           systemImage: "checkmark.circle.fill") { detail = .entry(completed) }
                        .buttonStyle(HeroActionStyle())
                } else if paused && !closed {
                    Button("Undo extra rest day") { store.update { $0.undoExtraRest(on: .now) } }
                        .buttonStyle(HeroActionStyle())
                } else if log.canAdvance(on: date) {
                    Button("Start workout", systemImage: "play.fill") {
                        if log.hasLongGap(on: date) { confirmGap = true; return }
                        store.update { $0.advance(on: .now) }
                        showWorkout = store.log.active != nil
                    }
                    .buttonStyle(HeroActionStyle())
                }
            }
            .padding(19)
            .foregroundStyle(Palette.heroText)
            .background { WaterBackdrop() }
            .clipShape(.rect(cornerRadius: 29))
            .overlay { RoundedRectangle(cornerRadius: 29).strokeBorder(Palette.glow.opacity(0.25), lineWidth: 1).allowsHitTesting(false) }

            if !log.hasCompletedWorkout(on: date) && !closed {
                Button("Change workout", systemImage: "arrow.left.arrow.right") { changeWorkout = true }
                    .buttonStyle(.bordered)
                if log.override(on: date) != nil {
                    Text("Changed from \(program.steps[log.scheduledStep(on: date)].name)")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }
            HStack(spacing: 10) {
                shortcut(savedMeasurement > 0 ? "Measurements saved" : "Body metrics",
                         icon: savedMeasurement > 0 ? "checkmark.circle" : "scalemass") { detail = .measurements }
                shortcut("4-week view", icon: "calendar") { detail = .projection }
            }
            .sensoryFeedback(.success, trigger: savedMeasurement)

            CaloriesCard(store: store)

            if log.isDeloadDue(on: date) || log.isDeloading(on: date) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(log.isDeloading(on: date) ? "Deload week in progress" : "Time for a deload?")
                        .font(.headline)
                    Text("Keep the same exercises for seven days with about half the sets and lighter weights.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                    if !log.isDeloading(on: date) {
                        HStack {
                            Button("Start deload") { store.update { $0.startDeload(on: .now) } }
                                .buttonStyle(.borderedProminent)
                            Button("Remind me in a week") { store.update { $0.postponeDeload(on: .now) } }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.lilac, in: .rect(cornerRadius: 16))
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(recovery ? "Recovery plan" : "Session plan")
                        .font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !recovery {
                        Text("\(session.exercises.count) lifts · \(session.setCount) sets")
                            .font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                    }
                }
                if recovery {
                    Text(session.isRest ? session.note ?? "Walk or stretch lightly and prioritize sleep." :
                            "Light walking or stretching is fine. Your cycle will pick up where it left off.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.surface, in: .rect(cornerRadius: 15))
                    if session.isRest, !closed, !paused, completed == nil {
                        Button("Extra rest day", systemImage: "moon") { store.update { $0.extraRest(on: .now) } }
                            .buttonStyle(.bordered)
                    }
                } else {
                    prescription(session)
                    if log.active == nil, completed == nil {
                        Button("Extra rest day", systemImage: "moon") { store.update { $0.extraRest(on: .now) } }
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func resolveGap(restart: Bool) {
        if store.update({ log in
            log.resolveGap(restart: restart)
            log.advance(on: .now)
        }) {
            showWorkout = store.log.active != nil
        }
    }

    private func shortcut(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(Palette.accent)
                Text(title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 11)
            .background(Palette.surface, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private func prescription(_ session: TrainingSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(session.exercises) { exercise in
                ExercisePrescription(exercise: exercise, store: store)
                if exercise.id != session.exercises.last?.id { Divider().overlay(Palette.rule) }
            }
            if let note = session.note {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                    .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: .rect(cornerRadius: 16))
    }

    private func cycle(_ date: Date) -> some View {
        let steps = store.log.program.steps
        let step = store.log.active.flatMap { active in steps.firstIndex { $0.id == active.session.id } } ?? store.log.scheduledStep(on: date)
        return Group {
            VStack(alignment: .leading, spacing: 6) {
                Text("Training cycle").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
                Text("\(store.log.program.name) · Cycle \(store.log.state.cycleCount + 1)").foregroundStyle(Palette.muted)
            }
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, session in
                    Button {
                        detail = .session(session)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .frame(width: 34, height: 34)
                                .background(step == index ? Palette.peach : Palette.lilac, in: .circle)
                                .accessibilityLabel("Step \(index + 1)")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.name).font(.headline)
                                Text(session.focus).font(.caption).foregroundStyle(Palette.muted)
                                if step == index {
                                    Text(store.log.active == nil ? "Up next" : "In progress")
                                        .font(.caption.weight(.bold)).foregroundStyle(Palette.muted)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.weight(.bold))
                                .foregroundStyle(Palette.muted).accessibilityHidden(true)
                        }
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    if session.id != steps.last?.id { Divider().overlay(Palette.rule) }
                }
            }
            .padding(.horizontal, 14)
            .background(Palette.surface, in: .rect(cornerRadius: 16))
            Button("Next four weeks", systemImage: "calendar") { detail = .projection }
                .buttonStyle(PrimaryButton())
            Button("Manage programs", systemImage: "slider.horizontal.3") { detail = .settings }
                .buttonStyle(.bordered)
            Button("Read training guide", systemImage: "book.closed") { detail = .guide }
                .buttonStyle(PrimaryButton())
        }
    }

    private var history: some View {
        let entries = store.log.visibleHistory.reversed()
        let workouts = entries.filter { !$0.session.isRest }
        let sets = workouts.reduce(0) { $0 + $1.setCount }

        return Group {
            Text("Workout history").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                metric(workouts.count, "Workouts", color: Palette.lilac)
                metric(sets, "Working sets", color: Palette.peach)
            }

            if entries.isEmpty {
                Text("Your log is empty")
                    .font(Palette.title(.title2))
                Text("Finish your first workout to see the reps and weights you logged here.")
                    .foregroundStyle(Palette.muted)
                Button("Back to today") { tab = .today }.buttonStyle(PrimaryButton())
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        Button {
                            detail = .entry(entry)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: entry.session.isRest ? "moon.zzz" : "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                                    .background(Palette.lilac, in: .circle)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.session.name).font(.headline)
                                    Text(entry.started.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption).foregroundStyle(Palette.muted)
                                }
                                Spacer(minLength: 2)
                                if !entry.session.isRest {
                                    Text("\(entry.setCount) sets").font(.caption).foregroundStyle(Palette.muted)
                                }
                                Image(systemName: "chevron.right").font(.caption.weight(.bold)).accessibilityHidden(true)
                            }
                            .contentShape(.rect)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        if entry.id != entries.last?.id { Divider().overlay(Palette.rule) }
                    }
                }
                .padding(.horizontal, 14)
                .background(Palette.surface, in: .rect(cornerRadius: 16))
            }
        }
    }

    private func metric(_ value: Int, _ label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted()).font(Palette.title(.largeTitle)).monospacedDigit()
            Text(label).font(.subheadline.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

private struct EntryDetail: View {
    let entry: WorkoutEntry
    let store: WorkoutStore

    var body: some View {
        Page {
            SheetHeader(title: entry.session.name)
            Text(entry.started.formatted(date: .complete, time: .omitted))
                .foregroundStyle(Palette.muted)
            if entry.energy != nil || entry.soreness != nil {
                HStack(spacing: 16) {
                    if let energy = entry.energy { Label("Energy \(energy)/5", systemImage: "bolt") }
                    if let soreness = entry.soreness { Label("Soreness \(soreness)/5", systemImage: "figure.cooldown") }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.accent)
            }
            if entry.session.isRest {
                Text(entry.session.note ?? "Recovery day")
                    .foregroundStyle(Palette.muted)
            }
            ForEach(entry.session.exercises) { exercise in
                let sets = entry.visibleSets(for: exercise)
                if !sets.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(exercise.name).font(.headline)
                        ExerciseMuscles(exercise: exercise, store: store, sessionID: entry.id)
                        if exercise.isExtra == true { Text("Extra").font(.caption.weight(.bold)).foregroundStyle(Palette.accent) }
                        ForEach(sets.indices, id: \.self) { index in
                            HStack {
                                Text(sets[index].isWarmup ? "Warm-up" : "Set \(sets[0...index].filter { !$0.isWarmup }.count)")
                                Spacer()
                                Text(setSummary(sets[index], perLeg: exercise.perLeg))
                            }
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(cornerRadius: 16))
                }
            }
        }
    }
}

func setSummary(_ set: WorkingSet, perLeg: Bool = false) -> String {
    let reps = "\(set.reps) reps\(perLeg ? " each leg" : "")"
    let load = set.weight.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) kg × " } ?? ""
    let effort = set.rir.map { " · \($0 == 3 ? "3+" : String($0)) RIR" } ?? ""
    return load + reps + effort
}
#endif
