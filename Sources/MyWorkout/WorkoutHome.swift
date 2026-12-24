#if os(iOS)
import WorkoutCore
import SwiftUI

struct WorkoutHome: View {
    private enum Tab: String, CaseIterable {
        case today = "Today", cycle = "Program", history = "History", insights = "Progress", coach = "Coach"

        var icon: String {
            switch self {
            case .today: "dumbbell.fill"
            case .cycle: "list.bullet.rectangle.fill"
            case .history: "clock.fill"
            case .insights: "chart.bar.fill"
            case .coach: "bubble.left.and.bubble.right.fill"
            }
        }
    }

    private enum Detail: Identifiable, Hashable {
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
        case session(TrainingSession), entry(WorkoutEntry), guide, settings, profile, equipment, library, programs, plates, projection, measurements, editProgram, coach(CoachNavigationRequest)

        var id: String {
            switch self {
            case let .session(session): "plan-\(session.id)"
            case let .entry(entry): entry.id.uuidString
            case .guide: "guide"
            case .settings: "settings"
            case .profile: "profile"
            case .equipment: "equipment"
            case .library: "library"
            case .programs: "programs"
            case .plates: "plates"
            case .projection: "projection"
            case .measurements: "measurements"
            case .editProgram: "edit-program"
            case let .coach(request): request.id.uuidString
            }
        }
    }

    let store: WorkoutStore
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.calendar) private var calendar
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var currentDate = Date.now
    @State private var tab = Tab.today
    @State private var detail: Detail?
    @State private var selectedWorkout: Detail?
    @State private var selectedProgramDetail: Detail?
    @State private var progressRootRequest: UUID?
    @State private var showWorkout = false
    @State private var workoutPresented = false
    @State private var detailPresented = false
    @State private var changeWorkoutPresented = false
    @State private var pendingTabRoute: CoachNavigationRequest?
    @State private var historyRoute: CoachAction?
    @State private var historySearch = ""
    @State private var historyProgram: UUID?
    @State private var historyDate: Date?
    @State private var historyType: WorkoutHistoryQuery.EntryKind = .all
    @State private var showHistoryFilters = false

    private var hasHistoryFilters: Bool {
        historyProgram != nil || historyDate != nil || historyType != .all || historyRoute != nil
    }
    @State private var presentedCoachNavigation: CoachNavigationRequest?
    @State private var workoutRoute: CoachNavigationRequest?
    @State private var confirmGap = false
    @State private var changeWorkout = false

    var body: some View {
        tabContent
        .modifier(QuickSetFeedbackInset(store: store))
        .onChange(of: store.pendingLaunchURL, initial: true) { _, pending in
            guard let url = pending else { return }
            store.pendingLaunchURL = nil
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
            DayWorkoutPicker(store: store, date: .now)
                .modifier(QuickSetFeedbackInset(store: store))
                .presentationDragIndicator(.visible)
                .onAppear { changeWorkoutPresented = true }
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
            detailSheet(item)
                .modifier(QuickSetFeedbackInset(store: store))
                .presentationDragIndicator(.visible)
        })
    }

    private var tabContent: some View {
        TabView(selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { section in
                Group {
                        if section == .coach {
                            CoachView(store: store)
                        } else if section == .insights {
                            WorkoutInsights(store: store, date: currentDate, resetRequest: progressRootRequest,
                                            openProfile: { detail = .profile }) { tab = .today }
                        } else {
                            if horizontalSizeClass == .regular && (section == .cycle || section == .history) {
                                NavigationSplitView {
                                    trainingPage(section, date: currentDate)
                                        .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 480)
                                } detail: {
                                    if let item = trainingSelection(for: section).wrappedValue {
                                        trainingDetail(item)
                                    } else {
                                        ContentUnavailableView(section == .history ? "Select a workout" : "Select a session",
                                                               systemImage: section == .history ? "clock" : "dumbbell")
                                    }
                                }.navigationSplitViewStyle(.balanced)
                            } else if section == .history || section == .cycle {
                                NavigationStack {
                                    trainingPage(section, date: currentDate)
                                        .navigationDestination(item: trainingSelection(for: section)) { item in
                                            trainingDetail(item)
                                        }
                                }
                            } else {
                                Page(maxWidth: horizontalSizeClass == .regular ? 1000 : Palette.pageWidth) { today(currentDate) }
                            }
                        }
                    }
                    .onAppear { acknowledgeTab(section) }
                .tag(section)
                .tabItem { Label(section.rawValue, systemImage: section.icon) }
            }
        }
        .background(Palette.paper)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            currentDate = .now
            while !Task.isCancelled {
                let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? Date.now.addingTimeInterval(3600)
                do { try await Task.sleep(for: .seconds(max(1, nextDay.timeIntervalSinceNow))) } catch { return }
                currentDate = .now
                store.refresh()
            }
        }
    }

    @ViewBuilder
    private func trainingPage(_ section: Tab, date: Date) -> some View {
        if section == .history {
            Page { history }
                .navigationTitle("History")
                .searchable(text: $historySearch, prompt: "Search workouts or exercises")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("History filters", systemImage: hasHistoryFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                            showHistoryFilters = true
                        }
                    }
                }
                .sheet(isPresented: $showHistoryFilters) { historyFilters }
        } else {
            Page { cycle(date) }.navigationTitle("Program")
        }
    }

    private func trainingSelection(for section: Tab) -> Binding<Detail?> {
        section == .history ? $selectedWorkout : $selectedProgramDetail
    }

    @ViewBuilder
    private func trainingDetail(_ item: Detail) -> some View {
        switch item {
        case let .session(session):
            let current = store.log.program.steps.first { $0.id == session.id }
            Page {
                if let current {
                    Text(current.focus).foregroundStyle(Palette.muted)
                    prescription(current)
                } else {
                    ContentUnavailableView("Session unavailable", systemImage: "dumbbell",
                                           description: Text("Choose a session from the active program."))
                }
            }.navigationTitle(current?.name ?? "Workout Plan")
        case let .entry(entry):
            EntryDetail(entry: entry, store: store, embedded: true)
                .navigationTitle(entry.session.name)
        case .projection:
            ProjectionView(store: store, embedded: true)
        default: EmptyView()
        }
    }

    private func openTrainingDetail(_ item: Detail) {
        if case .entry = item { selectedWorkout = item }
        else { selectedProgramDetail = item }
    }

    private func isPaneSelected(_ item: Detail) -> Bool {
        horizontalSizeClass == .regular && (selectedWorkout == item || selectedProgramDetail == item)
    }

    private var workoutCover: some View {
        WorkoutLogger(store: store, initialIntent: workoutRoute?.action)
            .modifier(QuickSetFeedbackInset(store: store))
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
                case .library: .exerciseLibrary
                case .programs: .programManager
                case .plates: .plateCalculator
                case .projection: .projection
                case .measurements: .measurements
                case .editProgram: .programEditor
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
            WorkoutPageSheet(title: session.name) {
                Text(session.focus).foregroundStyle(Palette.muted)
                prescription(session)
            }
        case let .entry(entry):
            NavigationStack {
                EntryDetail(entry: entry, store: store)
                    .navigationTitle(entry.session.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { detail = nil } } }
            }
        case .settings: NavigationStack { SettingsView(store:store) }
        case .profile: NavigationStack { ProfileView(store:store) }
        case .equipment: NavigationStack { EquipmentProfilesView(store:store) }
        case .library:
            NavigationStack {
                ExerciseLibraryView(store: store)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { detail = nil }
                        }
                    }
            }
        case .programs: NavigationStack { ProgramManagementView(store:store) }
        case .plates: PlateCalculatorView(store:store)
        case .projection: ProjectionView(store: store)
        case .measurements: MeasureSheet(store: store)
        case .editProgram: ProgramEditor(program: store.log.program, store: store)
        case .guide:
            WorkoutPageSheet(title: "Training guide") {
                Text("Not sure what a word means? See the Glossary at the bottom.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                ForEach(TrainingPlan.guide.indices, id: \.self) { index in
                    let (title, text) = TrainingPlan.guide[index]
                    VStack(alignment: .leading, spacing: 8) {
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
            case .cycle:
                selectedProgramDetail = nil
                showCoachTab(.cycle, for: request)
            case .history:
                if request.action.entryID != nil {
                    try presentHistoryEntry(request)
                    return
                }
                let action = request.action
                selectedWorkout = nil
                historySearch = ""
                clearHistoryFilters()
                historyRoute = action.step != nil || action.name != nil ? action : nil
                historyDate = action.day.flatMap { DayKey.date(from: $0, calendar: calendar) }
                historyProgram = action.program == nil ? nil : try store.screenProgram(action).id
                showCoachTab(.history, for: request)
            case .insights:
                progressRootRequest = request.id
                showCoachTab(.insights, for: request)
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
            guard !calendar.isDate($0.date, inSameDayAs: date) else { return false }
            if case let .step(index) = $0.kind { return !program.steps[index].isRest }
            return false
        }
        let nextLift = nextTrainingDay.flatMap { day -> TrainingSession? in
            if case let .step(index) = day.kind { return program.steps[index] }
            return nil
        }
        let recovery = log.active == nil && (completed?.session.isRest ?? (closed || paused || session.isRest))
        let stepNumber = min(step, max(0, program.steps.count - 1)) + 1
        let heroTitle = recovery ? (closed ? "Gym closed" : (paused ? "Extra rest day" : "Recovery day")) : session.name
        let heroSubtitle: String = {
            if recovery {
                if closed { return "Your next session stays ready when the gym reopens." }
                if paused { return "Extra rest is logged for today. Undo below if you want to train." }
                return session.note ?? "Recovery day in your plan."
            }
            if let active = log.active {
                let logged = min(active.requiredSetsLogged, max(1, active.session.setCount))
                return "\(logged) of \(max(1, active.session.setCount)) working sets logged"
            }
            if completed != nil { return session.focus.isEmpty ? session.name : session.focus }
            let summary = "\(session.exercises.count) exercises · \(session.setCount) working sets"
            if session.focus.isEmpty || session.focus == session.name { return summary }
            return "\(session.focus) · \(summary)"
        }()
        let heroProgress: Int = {
            if let active = log.active { return active.requiredSetsLogged }
            if let completed { return completed.setCount }
            return stepNumber
        }()
        let heroTotal: Int = {
            if let active = log.active { return max(1, active.session.setCount) }
            if let completed { return max(1, completed.session.setCount) }
            return max(1, program.steps.count)
        }()

        return Group {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if !textSize.isAccessibilitySize {
                        Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                            .font(.caption.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(Palette.muted)
                    }
                    Text("Today").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Button { detail = .profile } label: {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Palette.ink)
                        .frame(minWidth: 46, minHeight: 46)
                        .background(Palette.surface, in: .circle)
                        .overlay { Circle().strokeBorder(Palette.rule, lineWidth: 1).allowsHitTesting(false) }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Profile and settings")
            }
            if textSize.isAccessibilitySize {
                Text(date.formatted(date: .complete, time: .omitted))
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }

            let layout = horizontalSizeClass == .regular && !textSize.isAccessibilitySize
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("CYCLE \(log.state.cycleCount + 1) · SESSION \(stepNumber)")
                                    .font(.caption.weight(.semibold))
                                    .tracking(0.8)
                                    .foregroundStyle(Palette.glow)
                                Text(heroTitle)
                                    .font(.largeTitle.bold())
                                    .foregroundStyle(Palette.heroText)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            Spacer(minLength: 8)
                            PlateProgressMark(completed: heroProgress, total: heroTotal,
                                              tint: Palette.action,
                                              track: Palette.heroText.opacity(0.28),
                                              bar: Palette.heroText.opacity(0.45))
                        }
                        Text(heroSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(Palette.heroText.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)

                        if let active = log.active {
                            let total = max(1, active.session.setCount)
                            let logged = min(active.requiredSetsLogged, total)
                            VStack(alignment: .leading, spacing: 8) {
                                ProgressView(value: Double(logged), total: Double(total))
                                    .progressViewStyle(.linear)
                                    .tint(Palette.action)
                                    .accessibilityHidden(true)
                                if let lift = active.recommendedNextExercise {
                                    Text("Next set · \(lift.name)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Palette.heroText)
                                }
                            }
                            Button("Resume workout", systemImage: "play.fill") { showWorkout = true }
                                .buttonStyle(PrimaryButton())
                        } else if let completed {
                            Label(completed.session.isRest ? "Recovery logged" : "Done today · \(completed.setCount) working sets",
                                  systemImage: "checkmark.circle.fill")
                                .font(.headline)
                                .foregroundStyle(Palette.glow)
                            Button(completed.session.isRest ? "View recovery log" : "View logged workout",
                                   systemImage: "list.bullet") { detail = .entry(completed) }
                                .buttonStyle(PrimaryButton())
                        } else if paused && !closed {
                            Button("Undo extra rest day") { store.update { $0.undoExtraRest(on: .now) } }
                                .buttonStyle(PrimaryButton())
                        } else if log.canAdvance(on: date) {
                            if !session.isRest {
                                let preview = Array(session.exercises.prefix(3))
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(preview) { exercise in
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text(exercise.name).font(.headline)
                                                .foregroundStyle(Palette.heroText)
                                            Spacer(minLength: 8)
                                            Text(exercise.target)
                                                .font(.subheadline.weight(.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(Palette.heroText.opacity(0.85))
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                        if exercise.id != preview.last?.id {
                                            Rectangle().fill(Palette.heroText.opacity(0.16)).frame(height: 1).accessibilityHidden(true)
                                        }
                                    }
                                    if session.exercises.count > preview.count {
                                        Text("+\(session.exercises.count - preview.count) more")
                                            .font(.subheadline)
                                            .foregroundStyle(Palette.heroText.opacity(0.82))
                                    }
                                }
                                .padding(.top, 2)
                            }
                            Button(session.isRest ? "Log recovery day" : "Start workout",
                                   systemImage: session.isRest ? "moon" : "play.fill") {
                                if log.hasLongGap(on: date) { confirmGap = true; return }
                                store.update { $0.advance(on: .now) }
                                showWorkout = store.log.active != nil
                            }
                            .buttonStyle(PrimaryButton())
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Palette.heroText)
                    .background(Palette.hero, in: .rect(cornerRadius: 24))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24)
                            .strokeBorder(Palette.heroText.opacity(0.10), lineWidth: 1)
                            .allowsHitTesting(false)
                    }

                    if log.isDeloadDue(on: date) || log.isDeloading(on: date) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(log.isDeloading(on: date) ? "Deload week in progress" : "Time for a deload?")
                                .font(.headline)
                            Text("Keep the same exercises for seven days with about half the sets and lighter weights.")
                                .font(.subheadline).foregroundStyle(Palette.muted)
                            if !log.isDeloading(on: date) {
                                (textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))) {
                                    Button("Start deload") { store.update { $0.startDeload(on: .now) } }
                                        .buttonStyle(OutlineAction())
                                    Button("Remind me in a week") { store.update { $0.postponeDeload(on: .now) } }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.lilac, in: .rect(cornerRadius: Palette.panelRadius))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: 16) {
                    WeeklyTrainingStrip(log: log, date: date, calendarWeek: true)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: Palette.panelRadius)
                                .strokeBorder(Palette.rule, lineWidth: 1)
                                .allowsHitTesting(false)
                        }

                    if let nextTrainingDay, let nextLift {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Up next").font(.headline).accessibilityAddTraits(.isHeader)
                            Button { detail = .session(nextLift) } label: {
                                WorkoutSettingsRow(nextLift.name, symbol: "calendar",
                                                   detail: nextTrainingDay.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                            }
                            .buttonStyle(WorkoutRowButtonStyle())
                            .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
                            .clipShape(.rect(cornerRadius: Palette.panelRadius))
                            .overlay {
                                RoundedRectangle(cornerRadius: Palette.panelRadius)
                                    .strokeBorder(Palette.rule, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                        }
                    }

                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 12) {
                            if log.canChangeWorkout(on: date) {
                                Button("Change workout", systemImage: "arrow.left.arrow.right") { changeWorkout = true }
                                    .frame(minHeight: 44)
                                if log.override(on: date) != nil {
                                    Text("Changed from \(program.steps[log.scheduledStep(on: date)].name)")
                                        .font(.footnote).foregroundStyle(Palette.muted)
                                }
                            }
                            EquipmentProfileChip(store: store) { detail = .equipment }
                            if recovery {
                                Text(session.isRest ? session.note ?? "Recovery day" : "Your cycle will pick up where it left off.")
                                    .font(.subheadline).foregroundStyle(Palette.muted)
                            } else {
                                prescription(session)
                            }
                            if log.active == nil && completed == nil && !closed && !paused {
                                Button("Extra rest day", systemImage: "moon") { store.update { $0.extraRest(on: .now) } }
                                    .frame(minHeight: 44)
                            }
                            if store.log.activeProvider != nil { CoachAssist(store: store, title: "Plan today with Coach", prompt: "Review my next scheduled workout and recent training. Suggest a practical focus and explain any adjustment before changing my plan.") }
                        }.padding(.top, 8)
                    } label: {
                        Text(recovery ? "Recovery options" : "Exercises and options")
                            .font(.headline).frame(minHeight: 44)
                    }

                    DisclosureGroup("Recovery and measurements") {
                        VStack(alignment: .leading, spacing: 16) {
                            RollingWorkloadCard(log: log, date: date, compact: true)
                            CaloriesCard(store: store)
                            Button("Log measurements", systemImage: "scalemass") { detail = .measurements }
                                .buttonStyle(OutlineAction())
                        }.padding(.top, 12)
                    }.font(.headline)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func presentRequestedLogger() {
        if store.openLogger, showWorkout || workoutPresented {
            store.openLogger = false
            return
        }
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
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: .rect(cornerRadius: 16))
    }

    private func cycle(_ date: Date) -> some View {
        let steps = store.log.program.steps
        let step = store.log.active.flatMap { active in steps.firstIndex { $0.id == active.session.id } } ?? store.log.scheduledStep(on: date)
        return Group {
            VStack(alignment: .leading, spacing: 12) {
                Text(store.log.program.name).font(Palette.title(.title)).accessibilityAddTraits(.isHeader)
                Text("Cycle \(store.log.state.cycleCount + 1)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.muted)
                Button("Edit program", systemImage: "pencil") { detail = .editProgram }
                    .buttonStyle(PrimaryButton())
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { programDestinations }
                    VStack(alignment: .leading, spacing: 8) { programDestinations }
                }
            }
            .padding(.vertical, 4)
            Text("Cycle steps").font(Palette.title(.title3)).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, session in
                    Button {
                        openTrainingDetail(.session(session))
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(step == index ? Palette.accent : Palette.muted)
                                .frame(minWidth: 28, alignment: .leading)
                                .accessibilityLabel("Step \(index + 1)")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.name).font(.headline)
                                if !session.focus.isEmpty && session.focus != session.name { Text(session.focus).font(.subheadline).foregroundStyle(Palette.muted) }
                                if step == index {
                                    Text(store.log.active == nil ? "Up next" : "In progress")
                                        .font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.muted).accessibilityHidden(true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .background {
                        if isPaneSelected(.session(session)) { Palette.lilac }
                        else if step == index { Palette.peach }
                        else { Palette.surface }
                    }
                    .accessibilityAddTraits(isPaneSelected(.session(session)) ? .isSelected : [])
                    if session.id != steps.last?.id { Divider().overlay(Palette.rule) }
                }
            }
            .clipShape(.rect(cornerRadius: Palette.panelRadius))

            WorkoutSettingsGroup("Training tools") {
                Button { detail = .library } label: {
                    WorkoutSettingsRow("Exercise library", symbol: "books.vertical")
                }
                WorkoutSettingsDivider()
                Button { detail = .equipment } label: {
                    WorkoutSettingsRow("Equipment profiles", symbol: "dumbbell")
                }
                WorkoutSettingsDivider()
                Button { detail = .plates } label: {
                    WorkoutSettingsRow("Plate calculator", symbol: "scalemass")
                }
                WorkoutSettingsDivider()
                Button { detail = .guide } label: {
                    WorkoutSettingsRow("Training guide", symbol: "book.closed")
                }
            }
            CoachAssist(store:store,title:"Review my program",prompt:"Review the balance, exercise order and progression of my saved rotating program against my training preferences. Explain the most useful improvements. Keep changes as proposals for me to review.")
        }
    }

    private var programDestinations: some View {
        Group {
            Button("Switch Program", systemImage: "arrow.left.arrow.right") { detail = .programs }
            Button("Schedule", systemImage: "calendar") { openTrainingDetail(.projection) }
        }
        .buttonStyle(OutlineAction())
    }

    private var history: some View {
        let all = store.log.visibleHistory
        let query = WorkoutHistoryQuery(search: historySearch, day: historyDate, programID: historyProgram,
                                        exactWorkoutName: historyRoute?.step ?? historyRoute?.name, kind: historyType)
        let entries = query.matching(all, calendar: calendar)
        let months = Dictionary(grouping: entries) {
            calendar.dateInterval(of: .month, for: $0.started)?.start ?? $0.started
        }
        let workouts = entries.filter { !$0.session.isRest }
        let unavailableProgram = historyProgram.map { id in
            !store.log.programs.contains { $0.id == id } && !all.contains { $0.programID == id }
        } ?? false

        return Group {
            if hasHistoryFilters { activeHistoryFilters }
            if all.isEmpty {
                ContentUnavailableView {
                    Label("No Workouts Logged Yet", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("Finish a workout to see its sets here.")
                } actions: {
                    Button("Go to Today") { tab = .today }.buttonStyle(PrimaryButton())
                }
            } else if entries.isEmpty {
                ContentUnavailableView {
                    Label(unavailableProgram ? "Program Unavailable" : "No Matching Entries",
                          systemImage: "magnifyingglass")
                } description: {
                    Text(unavailableProgram ? "Clear the program filter to see saved workouts." : "Try another search or clear the filters.")
                } actions: {
                    Button("Clear Search and Filters") { historySearch = ""; clearHistoryFilters() }
                        .buttonStyle(OutlineAction())
                }
            } else {
                let recovery = entries.count - workouts.count
                Text("\(workouts.count) workouts · \(workouts.reduce(0) { $0 + $1.setCount }) working sets"
                     + (recovery > 0 ? " · \(recovery) recovery" : ""))
                    .font(WorkoutDesign.font(.footnote)).foregroundStyle(Palette.muted)
                    .monospacedDigit()
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(months.keys.sorted(by: >), id: \.self) { month in
                        if let group = months[month] {
                            WorkoutSettingsGroup(month.formatted(.dateTime.month(.wide).year())) {
                                ForEach(group) { entry in
                                    historyRow(entry)
                                    if entry.id != group.last?.id { WorkoutSettingsDivider() }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var activeHistoryFilters: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let historyDate {
                removableFilter(historyDate.formatted(date: .abbreviated, time: .omitted)) { self.historyDate = nil }
            }
            if let historyProgram {
                removableFilter(store.log.programs.first { $0.id == historyProgram }?.name ?? "Unavailable Program") {
                    self.historyProgram = nil
                }
            }
            if let name = historyRoute?.step ?? historyRoute?.name {
                removableFilter(name) { historyRoute = nil }
            }
            if historyType != .all {
                removableFilter(historyType.rawValue) { historyType = .all }
            }
        }
    }

    private func removableFilter(_ name: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 8) {
                Text(name)
                Image(systemName: "xmark").accessibilityHidden(true)
            }
        }
        .accessibilityLabel("Remove \(name) filter")
        .buttonStyle(OutlineAction())
    }

    private var historyFilters: some View {
        NavigationStack {
            Form {
                let loggedProgramIDs = Set(store.log.visibleHistory.map(\.programID))
                let programs = store.log.programs.filter {
                    !$0.record.isDeleted || loggedProgramIDs.contains($0.id) || $0.id == historyProgram
                }
                Picker("Program", selection: $historyProgram) {
                    Text("All Programs").tag(nil as UUID?)
                    ForEach(programs) { program in
                        Text(program.record.isDeleted ? "\(program.name) (Archived)" : program.name).tag(Optional(program.id))
                    }
                    if let historyProgram, !programs.contains(where: { $0.id == historyProgram }) {
                        Text("Unavailable Program").tag(Optional(historyProgram))
                    }
                }
                Picker("Entries", selection: $historyType) {
                    ForEach(WorkoutHistoryQuery.EntryKind.allCases, id: \.self) { type in Text(type.rawValue).tag(type) }
                }
                Toggle("Filter by Date", isOn: Binding(
                    get: { historyDate != nil }, set: { historyDate = $0 ? .now : nil }
                ))
                if let historyDate {
                    DatePicker("Workout Date", selection: Binding(
                        get: { self.historyDate ?? historyDate }, set: { self.historyDate = $0 }
                    ), in: ...Date.now, displayedComponents: .date)
                }
                Button("Clear Filters") { clearHistoryFilters() }.disabled(!hasHistoryFilters)
            }
            .workoutFormSurface()
            .navigationTitle("History Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showHistoryFilters = false } } }
        }
    }

    private func clearHistoryFilters() {
        historyRoute = nil
        historyProgram = nil
        historyDate = nil
        historyType = .all
    }

    private func historyRow(_ entry: WorkoutEntry) -> some View {
        Button {
            openTrainingDetail(.entry(entry))
        } label: {
            HistoryWorkoutRow(entry: entry)
        }
        .background(isPaneSelected(.entry(entry)) ? Palette.peach : Palette.surface)
        .accessibilityAddTraits(isPaneSelected(.entry(entry)) ? .isSelected : [])
    }


}

struct HistoryWorkoutRow: View {
    let entry: WorkoutEntry
    var showsDisclosure = true

    var body: some View {
        let date = entry.started.formatted(date: .abbreviated, time: .omitted)
        let rest = entry.session.isRest
        let volume = entry.volume
        let workingSets = entry.setCount
        let summary = "\(workingSets) working sets"
            + (volume > 0 ? " · \(volume.formatted(.number.precision(.fractionLength(0...1)))) kg weighted volume" : "")
        WorkoutSettingsRow(entry.session.name, symbol: rest ? "moon.zzz" : "checkmark",
                           detail: rest ? "\(date) · Recovery" : "\(date)\n\(summary)", showsDisclosure: showsDisclosure)
    }
}

private struct EntryDetail: View {
    let entry: WorkoutEntry
    let store: WorkoutStore
    var embedded = false
    @State private var editing = false

    var body: some View {
        let entry = store.log.visibleHistory.first { $0.id == self.entry.id } ?? self.entry
        if !store.log.visibleHistory.contains(where: { $0.id == entry.id }) {
            Page {
                ContentUnavailableView("Workout Deleted", systemImage: "clock.arrow.circlepath",
                                       description: Text("This log was removed from history and training calculations."))
            }
        } else {
        Page {
            Text(entry.started.formatted(date: .complete, time: .omitted))
                .foregroundStyle(Palette.muted)
            if !embedded {
                Button("Edit Workout Log", systemImage: "pencil") { editing = true }
                    .buttonStyle(OutlineAction())
            }
            if !entry.session.isRest { WorkoutRecapView(entry:entry,log:store.log) }
            if let note = entry.note, !note.isEmpty { Label(note,systemImage:"note.text").font(.subheadline) }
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
                    VStack(alignment: .leading, spacing: 12) {
                        Text(exercise.name).font(.headline)
                        ExerciseMuscles(exercise: exercise, store: store, sessionID: entry.id)
                        WorkoutVideoButton(store: store, exercise: exercise.name)
                        if let note = exercise.note, !note.isEmpty { Label(note,systemImage:"note.text").font(.subheadline) }
                        if exercise.isExtra == true { Text("Extra").font(.caption.weight(.semibold)).foregroundStyle(Palette.accent) }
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
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(cornerRadius: 16))
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                HistoryNotesButton(store: store, entry: entry)
                CoachAssist(store: store, title: "Review This Workout", prompt: "Review my saved workout with ID \(entry.id.uuidString). Explain performance, recovery check-in and useful next steps. Use getWorkoutRecap and the logged exercise data.")
            }
        }
        .toolbar {
            if embedded {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit Workout Log", systemImage: "pencil") { editing = true }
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
