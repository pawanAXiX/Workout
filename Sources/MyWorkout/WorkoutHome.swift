#if os(iOS)
import WorkoutCore
import SwiftUI

struct WorkoutHome: View {
    private enum Tab: String, CaseIterable {
        case today = "Today", cycle = "Program", history = "History", insights = "Progress", coach = "Coach"

        var icon: String {
            switch self {
            case .today: "dumbbell.fill"
            case .cycle: "calendar"
            case .history: "clock.arrow.circlepath"
            case .insights: "chart.bar.xaxis"
            case .coach: "bubble.left.and.bubble.right.fill"
            }
        }
    }

    private enum Detail: Identifiable {
        case session(TrainingSession), entry(WorkoutEntry), guide, settings, profile, equipment, programs, plates, projection, measurements, coach(CoachNavigationRequest)

        var id: String {
            switch self {
            case let .session(session): "plan-\(session.id)"
            case let .entry(entry): entry.id.uuidString
            case .guide: "guide"
            case .settings: "settings"
            case .profile: "profile"
            case .equipment: "equipment"
            case .programs: "programs"
            case .plates: "plates"
            case .projection: "projection"
            case .measurements: "measurements"
            case let .coach(request): request.id.uuidString
            }
        }
    }

    let store: WorkoutStore
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var tab = Tab.today
    @State private var detail: Detail?
    @State private var showWorkout = false
    @State private var workoutPresented = false
    @State private var detailPresented = false
    @State private var changeWorkoutPresented = false
    @State private var pendingTabRoute: CoachNavigationRequest?
    @State private var historyRoute: CoachAction?
    @State private var presentedCoachNavigation: CoachNavigationRequest?
    @State private var workoutRoute: CoachNavigationRequest?
    @State private var confirmGap = false
    @State private var changeWorkout = false

    var body: some View {
        tabContent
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
        .onChange(of: tab, initial: true) { _, current in
            store.coachTabVisible = current == .coach
            #if WORKOUT_TEST
            TestLabState.shared.screen = switch current {
            case .today: .today
            case .cycle: .cycle
            case .history: .history
            case .insights: .insights
            case .coach: .coach
            }
            #endif
            if let request = pendingTabRoute, !matches(request, tab: current) {
                pendingTabRoute = nil
                store.reportCoachNavigation(request, failure: "Tab navigation was interrupted.")
                presentCoachNavigation()
            }
        }
        .onChange(of: store.coachNavigation?.id, initial: true) { _, _ in presentCoachNavigation() }
        .onChange(of: store.coachOverlayPresented) { _, presented in
            if !presented {
                presentCoachNavigation()
                presentRequestedLogger()
            }
        }
        .onChange(of: store.openLogger) { _, _ in presentRequestedLogger() }
        .confirmationDialog("Return to training", isPresented: $confirmGap, titleVisibility: .visible) {
            Button("Resume where I left off") { resolveGap(restart: false) }
            Button("Restart at step 1") { resolveGap(restart: true) }
        } message: {
            Text("It’s been at least two weeks since your last workout in this program.")
        }
        .sheet(isPresented: $changeWorkout, onDismiss: {
            changeWorkoutPresented = false
            presentCoachNavigation()
            presentRequestedLogger()
        }) {
            DayWorkoutPicker(store: store, date: .now).presentationDragIndicator(.visible).onAppear { changeWorkoutPresented = true }
        }
        .fullScreenCover(isPresented: $showWorkout, onDismiss: {
            workoutRoute = nil
            workoutPresented = false
            presentCoachNavigation()
        }) { workoutCover }
        .sheet(item: $detail, onDismiss: {
            presentedCoachNavigation = nil
            detailPresented = false
            presentCoachNavigation()
            presentRequestedLogger()
        }, content: { item in
            detailSheet(item).presentationDragIndicator(.visible)
        })
    }

    private var tabContent: some View {
        TabView(selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { section in
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Group {
                        if section == .coach {
                            CoachView(store: store)
                        } else {
                            Page {
                                switch section {
                                case .today: today(context.date)
                                case .cycle: cycle(context.date)
                                case .history: history
                                case .insights: WorkoutInsights(store: store)
                                case .coach: EmptyView()
                                }
                            }
                        }
                    }
                    .onAppear { acknowledgeTab(section) }
                    .onChange(of: Calendar.current.startOfDay(for: context.date)) { _, _ in store.refresh() }
                }
                .tag(section)
                .tabItem { Label(section.rawValue, systemImage: section.icon) }
            }
        }
        .background(Palette.paper)
    }

    private var workoutCover: some View {
        WorkoutLogger(store: store, initialIntent: workoutRoute?.action)
            .onAppear {
                workoutPresented = true
                #if WORKOUT_TEST
                TestLabState.shared.screen = .workout
                #endif
                if let request = workoutRoute { store.reportCoachNavigation(request) }
            }
    }

    private func detailSheet(_ item: Detail) -> some View {
        detailContent(item)
            .onAppear {
                detailPresented = true
                #if WORKOUT_TEST
                TestLabState.shared.screen = switch item {
                case .session: .workoutDetail
                case .entry: .historyDetail
                case .guide: .guide
                case .settings: .settings
                case .profile: .profile
                case .equipment: .equipmentProfiles
                case .programs: .programManager
                case .plates: .plateCalculator
                case .projection: .projection
                case .measurements: .measurements
                case let .coach(request): request.screen
                }
                #endif
                if let request = presentedCoachNavigation { store.reportCoachNavigation(request) }
            }
    }

    @ViewBuilder
    private func detailContent(_ item: Detail) -> some View {
        switch item {
        case let .session(session):
            Page {
                SheetHeader(title: session.name)
                Text(session.focus).foregroundStyle(Palette.muted)
                prescription(session)
            }
        case let .entry(entry):
            EntryDetail(entry: entry, store: store)
        case .settings: NavigationStack { SettingsView(store:store) }
        case .profile: NavigationStack { ProfileView(store:store) }
        case .equipment: NavigationStack { EquipmentProfilesView(store:store) }
        case .programs: NavigationStack { ProgramManagementView(store:store) }
        case .plates: PlateCalculatorView(store:store)
        case .projection: ProjectionView(store: store)
        case .measurements: MeasureSheet(store: store)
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
        case let .coach(request):
            CoachScreenView(store: store, request: request)
        }
    }

    private func presentCoachNavigation() {
        if store.coachNavigation != nil, !store.coachOverlayPresented, detail != nil {
            detail = nil
            return
        }
        guard detail == nil, !detailPresented, !showWorkout, !workoutPresented,
              !changeWorkout, !changeWorkoutPresented, !store.coachOverlayPresented, pendingTabRoute == nil,
              let request = store.coachNavigation else { return }
        store.coachNavigationQueue.removeFirst()
        do {
            try store.validateCoachNavigation(request)
            #if WORKOUT_TEST
            TestLabState.shared.screen = request.screen
            #endif
            switch request.screen {
            case .today: showCoachTab(.today, for: request)
            case .cycle: showCoachTab(.cycle, for: request)
            case .history:
                if request.action.entryID != nil {
                    try presentHistoryEntry(request)
                    return
                }
                let action = request.action
                if action.program != nil { _ = try store.screenProgram(action) }
                historyRoute = action.day != nil || action.step != nil || action.program != nil || action.name != nil ? action : nil
                showCoachTab(.history, for: request)
            case .insights: showCoachTab(.insights, for: request)
            case .coach: showCoachTab(.coach, for: request)
            case .workout:
                workoutRoute = request
                showWorkout = true
                return
            case .guide:
                presentedCoachNavigation = request
                detail = .guide
                return
            case .historyDetail:
                try presentHistoryEntry(request)
                return
            case .workoutDetail:
                let step = try request.action.plannedWorkout(in: store.log)
                presentedCoachNavigation = request
                detail = .session(step)
                return
            default:
                presentedCoachNavigation = request
                detail = .coach(request)
                return
            }
        } catch {
            store.reportCoachNavigation(request, failure: error.localizedDescription)
        }
    }

    private func showCoachTab(_ target: Tab, for request: CoachNavigationRequest) {
        if tab == target {
            store.reportCoachNavigation(request)
        } else {
            pendingTabRoute = request
            tab = target
        }
    }

    private func matches(_ request: CoachNavigationRequest, tab: Tab) -> Bool {
        switch (request.screen, tab) {
        case (.today, .today), (.cycle, .cycle), (.history, .history), (.insights, .insights), (.coach, .coach): true
        default: false
        }
    }

    private func acknowledgeTab(_ shown: Tab) {
        guard let request = pendingTabRoute, matches(request, tab: shown) else { return }
        pendingTabRoute = nil
        store.reportCoachNavigation(request)
        presentCoachNavigation()
    }

    private func presentHistoryEntry(_ request: CoachNavigationRequest) throws {
        let entry = try request.action.historyDetail(in: store.log)
        presentedCoachNavigation = request
        detail = .entry(entry)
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
                    Text("Today").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Button { detail = .profile } label: {
                    Image(systemName:"person.crop.circle").font(.title3).frame(width:46,height:46).workoutGlassControl()
                }.buttonStyle(.plain).accessibilityLabel("Profile")

            }

            EquipmentProfileChip(store: store) { detail = .equipment }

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
                    if !textSize.isAccessibilitySize {
                        CycleRing(step:min(step,program.steps.count - 1) + 1,count:program.steps.count)
                    }
                }

                if textSize.isAccessibilitySize {
                    Text("Cycle step \(min(step,program.steps.count - 1) + 1) of \(program.steps.count)").font(.subheadline)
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
            .clipShape(.rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Palette.glow.opacity(0.25), lineWidth: 1).allowsHitTesting(false) }

            WeeklyTrainingStrip(log: log, date: date)

            if !log.hasCompletedWorkout(on: date) && !closed {
                Button("Change workout", systemImage: "arrow.left.arrow.right") { changeWorkout = true }
                    .buttonStyle(.bordered)
                if log.override(on: date) != nil {
                    Text("Changed from \(program.steps[log.scheduledStep(on: date)].name)")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }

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
            RollingWorkloadCard(log: log, date: date, compact: true)
            DisclosureGroup("Nutrition & measurements") {
                VStack(alignment: .leading, spacing: 16) {
                    CaloriesCard(store: store)
                    Button("Log measurements", systemImage: "scalemass") { detail = .measurements }
                        .buttonStyle(OutlineAction())
                }.padding(.top, 12)
            }.font(.headline)
            CoachAssist(store: store, title: "Plan today with Coach", prompt: "Review my next scheduled workout and recent training. Suggest a practical focus and explain any adjustment before changing my plan.")
        }
    }

    private func presentRequestedLogger() {
        if store.openLogger, !store.coachOverlayPresented, detail != nil { detail = nil; return }
        guard store.openLogger, detail == nil, !detailPresented, presentedCoachNavigation == nil, !changeWorkout, !changeWorkoutPresented, !workoutPresented, !store.coachOverlayPresented else { return }
        store.openLogger = false
        guard !showWorkout else { return }
        if store.log.active != nil {
            tab = .today
            showWorkout = true
        }
    }

    private func resolveGap(restart: Bool) {
        do {
            try store.saveTrainingGapChoice(restart: restart, start: true, programID: store.log.program.id)
            showWorkout = store.log.active != nil
        } catch { store.error = error.localizedDescription }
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
                Text("Your program").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
            CoachAssist(store:store,title:"Review my program",prompt:"Review the balance, exercise order and progression of my saved rotating program against my training preferences. Explain the most useful improvements. Keep changes as proposals for me to review.")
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
                .buttonStyle(OutlineAction())
            Button("Manage programs", systemImage: "slider.horizontal.3") { detail = .programs }
                .buttonStyle(PrimaryButton())
            Button("Equipment profiles", systemImage: "dumbbell") { detail = .equipment }
                .buttonStyle(OutlineAction())
            Button("Plate calculator",systemImage:"scalemass") { detail = .plates }.buttonStyle(OutlineAction())
            Button("Read training guide", systemImage: "book.closed") { detail = .guide }
                .buttonStyle(OutlineAction())
        }
    }

    private var history: some View {
        let entries = historyRoute.map { (try? $0.matchingHistory(in: store.log)) ?? [] }
            ?? Array(store.log.visibleHistory.reversed())
        let workouts = entries.filter { !$0.session.isRest }
        let sets = workouts.reduce(0) { $0 + $1.setCount }

        return Group {
            Text("Workout history").font(Palette.title(.largeTitle)).accessibilityAddTraits(.isHeader)
            if let historyRoute {
                HStack {
                    Text(historyRoute.day ?? historyRoute.step ?? historyRoute.name ?? historyRoute.program ?? "Filtered history")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                    Spacer()
                    Button("Show all") { self.historyRoute = nil }
                }
            }
            HStack(spacing: 12) {
                metric(workouts.count, "Workouts", color: Palette.lilac)
                metric(sets, "Working sets", color: Palette.peach)
            }

            if entries.isEmpty {
                Text("Your log is empty")
                    .font(Palette.title(.title2))
                Text(historyRoute == nil ? "Finish your first workout to see the reps and weights you logged here."
                     : "No logged workouts match this selection.")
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
    @State private var editing = false

    var body: some View {
        let entry = store.log.visibleHistory.first { $0.id == self.entry.id } ?? self.entry
        if !store.log.visibleHistory.contains(where: { $0.id == entry.id }) {
            Page { SheetHeader(title: "Workout Deleted"); Text("This log has been removed from history and app calculations.") }
        } else {
        Page {
            SheetHeader(title: entry.session.name)
            Text(entry.started.formatted(date: .complete, time: .omitted))
                .foregroundStyle(Palette.muted)
            if !entry.session.isRest { WorkoutRecapView(entry:entry,log:store.log) }
            if let note = entry.note, !note.isEmpty { Label(note,systemImage:"note.text").font(.subheadline) }
            Button("Edit or Delete Workout Log", systemImage: "pencil") { editing = true }
                .buttonStyle(.bordered)
            HistoryNotesButton(store:store,entry:entry)
            CoachAssist(store:store,title:"Review this workout",prompt:"Review my saved workout with ID \(entry.id.uuidString). Explain performance, recovery check-in and useful next steps. Use getWorkoutRecap and the logged exercise data.")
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
                        WorkoutVideoButton(store: store, exercise: exercise.name)
                        if let note = exercise.note, !note.isEmpty { Label(note,systemImage:"note.text").font(.subheadline) }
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
        .sheet(isPresented: $editing) { NavigationStack { HistoricalWorkoutEditor(store: store, entry: entry) } }
        }
    }
}

func setSummary(_ set: WorkingSet, perLeg: Bool = false) -> String {
    let reps = "\(set.reps) reps\(perLeg ? " each leg" : "")"
    let load = set.weight.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) kg × " } ?? ""
    let effort = set.rir.map { " · \($0 == 3 ? "3+" : String($0)) \(set.recommendedReps == nil ? "RIR" : "estimated RIR")" } ?? ""
    return load + reps + effort
}
#endif
