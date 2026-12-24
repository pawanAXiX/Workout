#if os(iOS)
import WorkoutCore
import SwiftUI
import UIKit

struct WorkoutLoggerDraft {
    let workoutID: UUID
    let exerciseID: String?
    let loggedSetIDs: [UUID]
    let inputDefaults: WorkoutSetDefaults
    let weight: String
    let reps: String
    let goodForm: Bool
    let reserve: Int?
    let warmup: Bool
    let warmupBase: Double?
    let optionsExpanded: Bool
}

struct WorkoutLogger: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var focused: Field?
    @State private var selected: String?
    @State private var selectedSetIDs: [UUID] = []
    @State private var inputDefaults = WorkoutSetDefaults()
    @State private var weight = ""
    @State private var reps = ""
    @State private var goodForm = true
    @State private var reserve: Int?
    @State private var warmup = false
    @State private var warmupBase: Double?
    @State private var swapExercise: Exercise?
    @State private var showError = false
    @State private var showStaleSet = false
    @State private var editingSet: ActiveSetEdit?
    @State private var showFinish = false
    @State private var finishEntry: WorkoutEntry?
    @State private var gymMode = false
    @State private var heldIdleTimer = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var addExercise = false
    @State private var optionsExpanded = false
    @State private var confirmDiscard = false
    @State private var removingExercise: Exercise?
    @State private var initializedWorkoutID: UUID?
    @State private var consumedInitialIntent = false
    @State private var showCoach = false
    @State private var coachPrompt: String?
    @State private var coachLoggerTarget: CoachLoggerTarget?
    @State private var utility: LoggerUtility?
    private enum LoggerUtility: Identifiable {
        case programs, equipment, superset(String), plates(Double?), workoutNote(UUID), exerciseNote(UUID,String)
        var id: String {
            switch self { case .programs: "programs"; case .equipment: "equipment"; case let .superset(id): "superset-\(id)"; case .plates: "plates"; case let .workoutNote(id): "workout-\(id)"; case let .exerciseNote(id,lift): "exercise-\(id)-\(lift)" }
        }
    }
    @State private var defaultsTarget: DefaultsTarget?

    private struct DefaultsTarget: Identifiable {
        let id = UUID()
        let exercise: Exercise?
    }
    @State private var coachWasPresented = false
    @State private var coachScreen: CoachNavigationRequest?
    @State private var coachScreenWasPresented = false

    private enum Field { case weight, reps }
    let store: WorkoutStore
    var initialIntent: CoachAction?

    var body: some View {
        Group {
            if let entry = store.log.active {
                logger(entry)
            } else {
                Palette.paper.ignoresSafeArea()
            }
        }
        .onAppear { initializeLogger(); updateIdleTimer() }
        .onDisappear { releaseIdleTimer() }
        .onChange(of: gymMode) { _, _ in updateIdleTimer() }
        .onChange(of: scenePhase) { _, _ in updateIdleTimer() }
        .onChange(of: store.log.active?.id) { old, _ in
            if let old, store.log.unfinishedWorkouts.contains(where:{$0.id == old}) { store.cachedLoggerDrafts[old] = currentDraft(workoutID:old) }
            initializedWorkoutID = nil
            updateIdleTimer()
            if store.log.active != nil { initializeLogger() }
            else {
                store.workoutLoggerDraft = nil
                presentCoachRequest()
            }
        }
        .onChange(of: store.coachNavigation?.id) { _, _ in presentCoachRequest() }
        .onChange(of: store.coachOverlayPresented) { _, presented in if !presented { presentCoachRequest() } }
        .sheet(isPresented: $showCoach, onDismiss: {
            coachWasPresented = false
            store.coachLoggerVisible = false
            refreshAfterCoach()
            presentCoachRequest()
        }) {
            CoachView(store: store, close: { showCoach = false }, initialPrompt: coachPrompt,
                      loggerTarget: coachLoggerTarget)
        }
        .sheet(item: $coachScreen, onDismiss: {
            coachScreenWasPresented = false
            refreshAfterCoach()
            presentCoachRequest()
        }) { request in
            CoachScreenView(store: store, request: request)
                .onAppear { store.reportCoachNavigation(request) }
        }
        .sheet(item: $editingSet, onDismiss: presentCoachRequest) { target in
            ActiveSetEditor(store: store, target: target)
        }
        .sheet(item:$utility,onDismiss:presentCoachRequest) { tool in
            utilityView(tool).presentationDragIndicator(.visible)
        }
        .sheet(item: $defaultsTarget, onDismiss: presentCoachRequest) { target in
            if let entry = store.log.active {
                let exercise = target.exercise
                NavigationStack {
                    WorkoutDefaultsForm(title: exercise?.name ?? entry.session.name,
                                        values: exercise == nil ? entry.session.setDefaults : exercise?.setDefaults,
                                        recovery: entry.session.recoveryDefaults, includesRecovery: exercise == nil) { values, recovery in
                        var draft = store.log
                        try draft.setLoggerDefaults(workoutID: entry.id, exerciseID: exercise?.id, values: values, recovery: recovery)
                        guard store.commit(draft) else { throw FileFormatError.message("Couldn’t save logging defaults.") }
                        if let active = store.log.active, let current = active.session.exercises.first(where: { $0.id == selected }),
                           active.workingSets(for: current).isEmpty {
                            select(current, entry: active)
                        }
                    }
                }
            }
        }
        .sheet(item: $swapExercise, onDismiss: presentCoachRequest) { exercise in
            SwapExerciseView(exercise: exercise, store: store) {
                if let entry = store.log.active, let updated = entry.session.exercises.first(where: { $0.id == exercise.id }) {
                    select(updated, entry: entry)
                }
            }
        }
        .sheet(isPresented: $addExercise, onDismiss: presentCoachRequest) {
            AddExerciseView(store: store) { id in
                if let entry = store.log.active, let exercise = entry.session.exercises.first(where: { $0.id == id }) {
                    select(exercise, entry: entry)
                }
            }
        }
        .sheet(isPresented: $showFinish, onDismiss: presentCoachRequest) {
            if let entry = finishEntry {
                FinishWorkoutSheet(store: store, entry: entry, showReceipt: true, onFinish: { showFinish = false; dismiss() })
            }
        }
        .sensoryFeedback(.success, trigger: store.log.active?.setCount) { old, new in
            (new ?? 0) > (old ?? 0)
        }
        .confirmationDialog("Remove exercise from this session?",isPresented:Binding(get:{removingExercise != nil},set:{if !$0 {removingExercise=nil}}),titleVisibility:.visible) {
            if let exercise = removingExercise {
                Button("Remove \(exercise.name)",role:.destructive) {
                    do {
                        var log = store.log
                        try log.removeSessionExercise(exercise.id)
                        if store.commit(log) { refreshAfterCoach(); WorkoutAccessibility.announce("Exercise removed from this session") }
                    } catch { store.error = error.localizedDescription }
                    removingExercise = nil
                }
            }
            Button("Cancel",role:.cancel) { removingExercise=nil }
        } message: {
            let count = removingExercise.map { store.log.active?.visibleSets(for:$0).count ?? 0 } ?? 0
            Text(count > 0 ? "This also removes its \(count) logged sets from this session. The original program is unchanged." : "Only this session changes. The original program is unchanged.")
        }
        .alert("Discard this workout?", isPresented: $confirmDiscard) {
            Button("Keep workout", role: .cancel) {}
            Button("Discard workout", role: .destructive) {
                store.update { $0.discard() }
                if store.log.active == nil { dismiss() }
            }
        } message: {
            Text("Your logged sets for this session will be deleted and this step will stay next in the cycle.")
        }
        .alert("Set log updated", isPresented: $showStaleSet) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Review the current set before logging again.")
        }
    }

    @ViewBuilder
    private func utilityView(_ tool:LoggerUtility) -> some View {
            switch tool {
            case .programs: NavigationStack { ProgramManagementView(store:store) }
            case .equipment: NavigationStack { EquipmentProfilesView(store:store) }
            case let .superset(id): SupersetEditor(store: store, exerciseID: id)
            case let .plates(weight): PlateCalculatorView(store:store,targetKg:weight)
            case let .workoutNote(id):
                WorkoutNotesEditor(title:"Workout notes",text:store.log.active?.note,limit:4000) { note in
                    guard store.log.active?.id == id else { throw FileFormatError.message("The active workout changed. Reopen its notes.") }
                    try saveTool(CoachAction.workoutNote(note))
                }
            case let .exerciseNote(id,placement):
                let lift = store.log.active?.session.exercises.first { $0.id == placement }
                WorkoutNotesEditor(title:"Exercise notes",text:lift?.note) { note in
                    guard store.log.active?.id == id else { throw FileFormatError.message("The active workout changed. Reopen its notes.") }
                    try saveTool(CoachAction.exerciseNote(note,exercise:placement,permanent:lift.map { hasMatchingPlannedPlacement($0) } ?? false))
                }
            }
    }

    private func initializeLogger() {
        guard let entry = store.log.active, initializedWorkoutID != entry.id else { return }
        initializedWorkoutID = entry.id
        store.refreshAISetSuggestionsIfNeeded()
        let saved = store.cachedLoggerDrafts[entry.id] ?? store.workoutLoggerDraft
        store.workoutLoggerDraft = nil
        if let saved, saved.workoutID == entry.id,
           let exercise = entry.session.exercises.first(where: { $0.id == saved.exerciseID }),
           entry.visibleSets(for: exercise).map(\.id) == saved.loggedSetIDs,
           entry.nextSetInput(for: exercise) == saved.inputDefaults {
            inputDefaults = saved.inputDefaults
            selected = saved.exerciseID
            selectedSetIDs = saved.loggedSetIDs
            weight = saved.weight
            reps = saved.reps
            goodForm = saved.goodForm
            reserve = saved.reserve
            warmup = saved.warmup
            warmupBase = saved.warmupBase
            optionsExpanded = saved.optionsExpanded
        } else if let exercise = nextExercise(in: entry) {
            select(exercise, entry: entry)
        }
        if let initialIntent, !consumedInitialIntent { consumedInitialIntent = true; applyIntent(initialIntent,in:entry) }
    }

    private func refreshAfterCoach() {
        if let entry = store.log.active, !entry.session.exercises.contains(where:{$0.id == selected}) {
            if let next = nextExercise(in:entry) { select(next,entry:entry) }
            else { selected = nil; selectedSetIDs = [] }
            return
        }
        guard let entry = store.log.active, let selected,
              let exercise = entry.session.exercises.first(where: { $0.id == selected }),
              entry.visibleSets(for: exercise).map(\.id) != selectedSetIDs
                || entry.nextSetInput(for: exercise) != inputDefaults else { return }
        if entry.workingSets(for: exercise).count < exercise.sets {
            select(exercise, entry: entry)
        } else if let next = nextExercise(in: entry) {
            select(next, entry: entry)
        } else {
            self.selected = nil
            selectedSetIDs = []
        }
    }

    private func applyIntent(_ action: CoachAction, in entry: WorkoutEntry) {
        let named = try? store.screenExercise(action)
        let needsSuggestion = action.warmupNumber != nil || action.useSetDefaults == true
        let exercise = named ?? (needsSuggestion ? try? action.activeSetExercise(in: store.log) : nil)
        if let exercise {
            if exercise.id != selected || entry.visibleSets(for: exercise).map(\.id) != selectedSetIDs {
                select(exercise, entry: entry)
            }
            if needsSuggestion, let values = try? action.suggestedSetInput(for: exercise, in: store.log) {
                if action.warmupNumber != nil {
                    warmupBase = store.log.warmupWorkingLoad(for: exercise, in: entry, entered: action.warmupBaseKg)
                }
                weight = values.weightKg?.formatted(.number.grouping(.never)) ?? ""
                reps = values.reps.map(String.init) ?? ""
                warmup = values.warmup ?? false
                goodForm = values.goodForm ?? true
            }
        }
        if action.bodyweight == true { weight = "" }
        else if let kg = action.weightKg { weight = kg.formatted(.number.grouping(.never)) }
        if let count = action.reps { reps = String(count) }
        if let warm = action.warmup { warmup = warm }
        if let form = action.goodForm { goodForm = form }
    }

    private func closeLogger() {
        if let entry = store.log.active {
            store.workoutLoggerDraft = WorkoutLoggerDraft(workoutID: entry.id, exerciseID: selected,
                                                         loggedSetIDs: selectedSetIDs, inputDefaults: inputDefaults, weight: weight, reps: reps,
                                                         goodForm: goodForm, reserve: reserve, warmup: warmup, warmupBase: warmupBase,
                                                         optionsExpanded: optionsExpanded)
        }
        if let draft = store.workoutLoggerDraft { store.cachedLoggerDrafts[draft.workoutID] = draft }
        dismiss()
    }

    private func currentDraft(workoutID:UUID) -> WorkoutLoggerDraft {
        WorkoutLoggerDraft(workoutID:workoutID,exerciseID:selected,loggedSetIDs:selectedSetIDs,inputDefaults:inputDefaults,
            weight:weight,reps:reps,goodForm:goodForm,reserve:reserve,warmup:warmup,warmupBase:warmupBase,optionsExpanded:optionsExpanded)
    }

    private func presentCoachRequest() {
        guard !store.coachOverlayPresented, !coachScreenWasPresented, swapExercise == nil, defaultsTarget == nil, !addExercise, !showFinish, !confirmDiscard, editingSet == nil, utility == nil, removingExercise == nil else { return }
        let request = store.coachNavigation
        if coachWasPresented {
            if request != nil { showCoach = false }
            return
        }
        guard let entry = store.log.active else { dismiss(); return }
        guard let request else { return }
        if request.screen.needsMainNavigation {
            closeLogger()
            return
        }
        store.coachNavigationQueue.removeFirst()
        do {
            try store.validateCoachNavigation(request)
            if request.screen == .workout {
                applyIntent(request.action, in: entry)
                store.reportCoachNavigation(request)
            } else {
                coachScreenWasPresented = true
                coachScreen = request
            }
        } catch {
            store.reportCoachNavigation(request, failure: error.localizedDescription)
        }
    }

    private func logger(_ entry: WorkoutEntry) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if let current = entry.session.exercises.first(where: { $0.id == selected }) {
                        currentExercise(current, entry: entry)
                            .id("current-exercise")
                    } else if entry.session.exercises.isEmpty {
                        ContentUnavailableView("No exercises in this session", systemImage: "dumbbell",
                                               description: Text("Add an exercise to continue, or discard this session."))
                            .padding(20)
                    } else {
                        VStack(spacing: WorkoutDesign.contentGap) {
                            if (textSize.isAccessibilitySize || focused != nil), let deadline = store.log.restDeadline {
                                RestTimer(deadline: deadline, store: store)
                            }
                            ContentUnavailableView("Workout sets", systemImage: "dumbbell",
                                                   description: Text("Select an exercise below to see its sets."))
                        }
                        .padding(20)
                    }

                    VStack(alignment: .leading, spacing: WorkoutDesign.contentGap) {
                        if let current = entry.session.exercises.first(where: { $0.id == selected }) {
                            setHistory(current, entry: entry)
                            if let next = entry.nextSupersetExercise(after: current) ?? entry.session.exercises.first(where: {
                                $0.id != current.id && entry.workingSets(for: $0).count < $0.sets
                            }) {
                                exerciseRow(next, entry: entry, isNext: true)
                            }
                            exerciseTools(current, entry: entry)
                        }
                        workoutProgress(entry)
                        workoutExerciseList(entry)
                        if entry.session.exercises.isEmpty {
                            Button("Add exercise", systemImage: "plus") { addExercise = true }
                                .buttonStyle(OutlineAction())
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(topLeadingRadius: WorkoutDesign.sheetRadius,
                                                          topTrailingRadius: WorkoutDesign.sheetRadius))
                }
                .frame(maxWidth: Palette.pageWidth)
                .frame(maxWidth: .infinity)
            }
            .background { Palette.backdrop }
            .foregroundStyle(Palette.ink)
            .scrollDismissesKeyboard(.interactively)
            .workoutKeyboardToolbar()
            .onChange(of: entry.session.exercises.first(where: { $0.id == selected }).map { entry.visibleSets(for: $0).map(\.id) }) { _, latest in
                guard selected != nil, latest != selectedSetIDs else { return }
                focused = nil
                refreshAfterCoach()
            }
            .onChange(of: selected) { _, next in
                guard next != nil else { return }
                store.refreshAISetSuggestionsIfNeeded()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    proxy.scrollTo("current-exercise", anchor: .top)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 8) {
                    Button { closeLogger() } label: {
                        Label("Today", systemImage: "chevron.left")
                            .labelStyle(.iconOnly)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Palette.surface, in: .circle)
                            .overlay { Circle().strokeBorder(Palette.rule, lineWidth: 1).allowsHitTesting(false) }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Today, keep workout")
                    Spacer(minLength: 0)
                    if gymMode && !textSize.isAccessibilitySize {
                        Image(systemName: "sun.max.fill").foregroundStyle(Palette.accent)
                            .accessibilityLabel("Gym mode on")
                    }
                    if !textSize.isAccessibilitySize {
                        Button { openCoach() } label: {
                            Label("Ask Coach", systemImage: "bubble.left.and.bubble.right")
                                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                    workoutOptions(entry)
                    Button {
                        focused = nil
                        finishEntry = entry
                        showFinish = true
                    } label: {
                        Text("Finish").font(.headline).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                    }
                    .foregroundStyle(entry.requiredSetsLogged == 0 ? Palette.muted : Palette.accent)
                    .disabled(entry.requiredSetsLogged == 0)
                    .accessibilityHint(entry.requiredSetsLogged == 0 ? "Log one set to finish." : "Review and save this workout")
                }
                .font(WorkoutDesign.font(.subheadline))
                .padding(.horizontal, 20)
                .frame(maxWidth: Palette.pageWidth)
                .frame(maxWidth: .infinity)
                .background(Palette.paper)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !textSize.isAccessibilitySize, focused == nil, let deadline = store.log.restDeadline {
                        RestTimer(deadline: deadline, store: store)
                            .frame(maxWidth: Palette.pageWidth)
                            .padding(.horizontal, 20)
                    }
                    if entry.requiredSetsLogged == 0 {
                        Text("Log one working set to finish.")
                            .font(.caption).foregroundStyle(Palette.muted)
                            .padding(.top, 6)
                    }
                    logSetBar(entry)
                }
                .frame(maxWidth: .infinity)
                .background(Palette.paper)
            }
        }
    }

    @ViewBuilder
    private func logSetBar(_ entry: WorkoutEntry) -> some View {
        if let current = entry.session.exercises.first(where: { $0.id == selected }) {
            let working = entry.workingSets(for: current)
            if working.count < current.sets {
                let expectedSetIDs = entry.visibleSets(for: current).map(\.id)
                Button(warmup ? "Log warm-up" : "Log set \(working.count + 1)") {
                    logSet(for: current, workoutID: entry.id, expectedSetIDs: expectedSetIDs)
                }
                .buttonStyle(PrimaryButton())
                .padding(.vertical, gymMode ? 8 : 0)
                .accessibilityHint(warmup ? "Saves this warm-up set" : "Saves set \(working.count + 1) to this workout")
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .frame(maxWidth: Palette.pageWidth)
                .frame(maxWidth: .infinity)
                .background { Palette.paper.ignoresSafeArea(.container, edges: .bottom) }
            }
        }
    }

    private func updateIdleTimer() {
        if gymMode && scenePhase == .active && store.log.active != nil {
            if !UIApplication.shared.isIdleTimerDisabled {
                UIApplication.shared.isIdleTimerDisabled = true
                heldIdleTimer = true
            }
        } else { releaseIdleTimer() }
    }

    private func releaseIdleTimer() {
        if heldIdleTimer {
            UIApplication.shared.isIdleTimerDisabled = false
            heldIdleTimer = false
        }
    }

    private func workoutOptions(_ entry: WorkoutEntry) -> some View {
        Menu {
            Section("Session") {
                if textSize.isAccessibilitySize { Button("Ask Coach", systemImage: "bubble.left.and.bubble.right") { openCoach() } }
                Button("Add exercise", systemImage: "plus") { focused = nil; addExercise = true }
                Button("Workout notes", systemImage: "note.text") {
                    focused = nil
                    utility = .workoutNote(entry.id)
                }
                Button("Equipment", systemImage: "dumbbell") { focused = nil; utility = .equipment }
            }
            Section("Workout settings") {
                Toggle("Gym mode · keep screen awake", isOn: $gymMode)
                Button("Switch program", systemImage: "arrow.left.arrow.right") { focused = nil; utility = .programs }
                Button("Plate calculator", systemImage: "scalemass") { focused = nil; utility = .plates(parseWeight()) }
                Button("Workout defaults", systemImage: "slider.horizontal.3") {
                    focused = nil
                    defaultsTarget = DefaultsTarget(exercise: nil)
                }
            }
            Section {
                Button("Discard workout", systemImage: "trash", role: .destructive) {
                    focused = nil
                    confirmDiscard = true
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Workout options")
    }

    private func workoutProgress(_ entry: WorkoutEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.session.name).font(.headline)
                .accessibilityAddTraits(.isHeader)
            ProgressView(value: Double(entry.requiredSetsLogged), total: Double(max(1, entry.session.setCount))) {
                Text("\(entry.requiredSetsLogged) of \(entry.session.setCount) planned working sets")
                    .font(WorkoutDesign.font(.subheadline)).foregroundStyle(Palette.muted)
            }
            .tint(Palette.accent)
            if entry.isDeload {
                Label("Deload session", systemImage: "leaf")
            }
            if let note = entry.session.note { Text(note).foregroundStyle(Palette.muted) }
            if let note = entry.note, !note.isEmpty {
                Label(note, systemImage: "note.text").foregroundStyle(Palette.muted)
            }
        }
        .font(WorkoutDesign.font(.subheadline))
    }

    private func currentExercise(_ exercise: Exercise, entry: WorkoutEntry) -> some View {
        let working = entry.workingSets(for: exercise)
        return VStack(spacing: WorkoutDesign.contentGap) {
            exerciseCover(exercise)
            if (textSize.isAccessibilitySize || focused != nil), let deadline = store.log.restDeadline {
                RestTimer(deadline: deadline, store: store)
            }
            if working.count < exercise.sets {
                let progression = store.log.progression(for: exercise, in: entry, deload: entry.isDeload)
                setEntry(exercise, index: working.count, progression: progression, entry: entry)
            } else {
                Label("All \(exercise.sets) working sets logged", systemImage: "checkmark.circle.fill")
                    .font(WorkoutDesign.font(.subheadline))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 24)
    }

    private func exerciseCover(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(exercise.name)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(exercise.target).foregroundStyle(Palette.muted).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func workoutExerciseList(_ entry: WorkoutEntry) -> some View {
        DisclosureGroup("Workout exercises") {
            VStack(alignment: .leading, spacing: 0) {
                if !entry.session.exercises.isEmpty {
                    Button("Add exercise", systemImage: "plus") { addExercise = true }
                        .frame(minHeight: 44)
                    if entry.requiredSetsLogged > 0 && !entry.isDeload { optionalCore(entry) }
                }
                ForEach(entry.session.exercises) { exercise in
                    exerciseRow(exercise, entry: entry)
                    Divider().overlay(Palette.rule)
                }
            }
            .padding(.top, 4)
        }
        .font(WorkoutDesign.font(.subheadline, bold: true))
    }

    private func exerciseRow(_ exercise: Exercise, entry: WorkoutEntry, isNext: Bool = false) -> some View {
        let count = entry.workingSets(for: exercise).count
        return Button {
            focused = nil
            select(exercise, entry: entry)
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    if isNext { Text("Up next").foregroundStyle(Palette.muted) }
                    Text(exercise.name).font(WorkoutDesign.font(.subheadline, bold: true))
                    Text("\(count) of \(exercise.sets) sets").foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected == exercise.id ? "checkmark.circle.fill" : "chevron.right")
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
            }
            .font(WorkoutDesign.font(.subheadline))
            .padding(isNext ? 12 : 8)
            .frame(minHeight: WorkoutDesign.rowHeight)
            .background(isNext ? Palette.insetSurface : Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == exercise.id ? .isSelected : [])
    }

    private func setHistory(_ exercise: Exercise, entry: WorkoutEntry) -> some View {
        let saved = entry.visibleSets(for: exercise)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Set history")
                    .font(WorkoutDesign.font(.subheadline, bold: true))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                Text(saved.count == 1 ? "1 set" : "\(saved.count) sets")
                    .font(WorkoutDesign.font(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .monospacedDigit()
            }
            .padding(.bottom, 12)
            Divider().overlay(Palette.rule)
            if saved.isEmpty {
                Text("No sets logged for this exercise yet.")
                    .font(WorkoutDesign.font(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: 44, alignment: .leading)
            }
            ForEach(Array(saved.enumerated()), id: \.element.id) { index, set in
                let label = set.isWarmup ? "Warm-up" : "Set \(saved[...index].filter { !$0.isWarmup }.count)"
                Button {
                    focused = nil
                    editingSet = ActiveSetEdit(workoutID: entry.id, exercise: exercise, set: set)
                } label: {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            setHistoryLabel(label, set: set, perLeg: exercise.perLeg)
                            Spacer(minLength: 0)
                            setHistoryValue(set)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            setHistoryLabel(label, set: set, perLeg: exercise.perLeg)
                            setHistoryValue(set)
                        }
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: WorkoutDesign.rowHeight, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(WorkoutRowButtonStyle())
                .accessibilityLabel("\(label), \(setSummary(set, perLeg: exercise.perLeg))")
                .accessibilityHint("Edit this logged set")
                Divider().overlay(Palette.rule)
            }
            if !saved.isEmpty {
                Button("Undo last set") {
                    focused = nil
                    if store.update({ $0.undoSet(for: exercise.id) }), let updated = store.log.active {
                        select(exercise, entry: updated)
                    }
                }
                .font(WorkoutDesign.font(.subheadline, bold: true))
                .frame(minHeight: 44)
            }
        }
    }

    private func setHistoryLabel(_ label: String, set: WorkingSet, perLeg: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(WorkoutDesign.font(.subheadline, bold: true))
            Text("\(set.reps) reps\(perLeg ? " per leg" : "")")
                .font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
            if let rir = set.rir {
                Text("\(rir == 3 ? "3+" : String(rir)) \(set.recommendedReps == nil ? "RIR" : "estimated RIR")")
                    .font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
            }
        }
    }

    @ViewBuilder
    private func setHistoryValue(_ set: WorkingSet) -> some View {
        if let load = set.weight {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(load.formatted(.number.precision(.fractionLength(0...2))))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                Text("kg").font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
            }
        } else {
            Text("No weight").font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder
    private func optionalCore(_ entry: WorkoutEntry) -> some View {
        let available = TrainingPlan.optionalCore.filter { option in
            !entry.session.exercises.contains { option.exerciseID == $0.exerciseID }
        }
        let count = store.log.coreSessionsInCycle
        if !available.isEmpty && count < 2 {
            Menu {
                ForEach(available) { exercise in
                    Button("\(exercise.name) · \(exercise.target)") {
                        if store.update({ $0.addCore(exercise) }), let active = store.log.active,
                           active.session.exercises.contains(where: { $0.id == exercise.id }) {
                            select(exercise, entry: active)
                        }
                    }
                }
            } label: {
                Label("Add optional core · \(count)/2 sessions", systemImage: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
    }

    private func exerciseTools(_ exercise: Exercise, entry: WorkoutEntry) -> some View {
        let saved = entry.visibleSets(for: exercise)
        let working = entry.workingSets(for: exercise)
        let complete = working.count >= exercise.sets
        return VStack(alignment: .leading, spacing: 8) {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    ExerciseMuscles(exercise: exercise)
                    WorkoutVideoButton(store: store, exercise: exercise.name)
                }
            } label: {
                Text("Muscles and technique").frame(minHeight: 44)
            }
            if let note = exercise.note, !note.isEmpty {
                Label(note, systemImage: "note.text").font(.subheadline).padding(.vertical, 8)
            }
            if complete, case let progression = store.log.progression(for: exercise, in: entry, deload: entry.isDeload), !progression.previousHit.isEmpty {
                Text("Last logged: \(progression.previousHitExercise ?? exercise.name)")
                    .font(.caption.weight(.bold))
                Text(progression.previousHit.map { setSummary($0, perLeg: exercise.perLeg) }.joined(separator: " / "))
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            Menu {
                Section("Exercise") {
                    Button("Set up superset", systemImage: "link") { focused = nil; utility = .superset(exercise.id) }
                        .disabled(!saved.isEmpty)
                    if saved.isEmpty {
                        Button("Swap exercise", systemImage: "arrow.left.arrow.right") { focused = nil; swapExercise = exercise }
                    }
                    Button("Exercise notes", systemImage: "note.text") { focused = nil; utility = .exerciseNote(entry.id, exercise.id) }
                }
                Section("Exercise settings") {
                    Button("Ask Coach about this exercise", systemImage: "bubble.left.and.bubble.right") {
                        openCoach(prompt: "Review the selected exercise in my workout logger and suggest a practical next step. Ask before changing anything.", exercise: exercise)
                    }
                    Button("Plate calculator", systemImage: "scalemass") { focused = nil; utility = .plates(parseWeight()) }
                    Button("Exercise defaults", systemImage: "slider.horizontal.3") {
                        focused = nil
                        defaultsTarget = DefaultsTarget(exercise: exercise)
                    }
                    Toggle("Automatic rest after a set", isOn: Binding(get: { exercise.automaticRest != false }, set: { enabled in
                        do { try saveTool(CoachAction.automaticRest(enabled, exercise: exercise.id, permanent: hasMatchingPlannedPlacement(exercise))) }
                        catch { store.error = error.localizedDescription }
                    }))
                    Toggle("Machine weights (5 kg steps)", isOn: Binding(get: { exercise.machineWeightIncrement == true }, set: { enabled in
                        do {
                            var updated = store.log
                            try updated.setMachineWeightIncrement(enabled, workoutID: entry.id, placementID: exercise.id,
                                                                  exerciseID: exercise.exerciseID, permanent: hasMatchingPlannedPlacement(exercise))
                            guard store.commit(updated) else { throw FileFormatError.message(store.error ?? "Couldn’t save this change.") }
                            store.refreshAISetSuggestionsIfNeeded()
                        } catch { store.error = error.localizedDescription }
                    }))
                }
                Section {
                    Button("Remove from this session", systemImage: "minus.circle", role: .destructive) {
                        focused = nil
                        removingExercise = exercise
                    }
                }
            } label: {
                Label("Exercise tools", systemImage: "ellipsis.circle")
                    .font(WorkoutDesign.font(.subheadline, bold: true))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityHint("Notes, plate calculator, rest timer, defaults and Coach")
        }
    }

    private func setOptions(_ exercise: Exercise, entry: WorkoutEntry) -> some View {
        let workingLoad = store.log.warmupWorkingLoad(for: exercise, in: entry, entered: warmupBase ?? parseWeight())
        let warmups = store.log.warmupTargets(for: exercise, load: workingLoad)
        let warmupIndex = entry.visibleSets(for: exercise).filter(\.isWarmup).count
        let hasWorkingSets = !entry.workingSets(for: exercise).isEmpty
        return DisclosureGroup("Set options", isExpanded: $optionsExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $warmup) { Label("Warm-up set", systemImage: "flame") }
                if !hasWorkingSets, warmups.indices.contains(warmupIndex) {
                    let target = warmups[warmupIndex]
                    Button {
                        warmupBase = workingLoad
                        warmup = true
                        weight = target.weight.map(formattedWeight) ?? ""
                        reps = String(target.reps)
                    } label: {
                        Label("Use warm-up \(warmupIndex + 1): \(target.reps) reps at \(target.weight?.formatted() ?? "0") kg",
                              systemImage: "flame")
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .font(WorkoutDesign.font(.subheadline, bold: true))
                } else if !hasWorkingSets, exercise.category == .compound, warmups.isEmpty {
                    Text("Enter your intended working weight to see lighter warm-up sets.")
                        .font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
                }
            }
            .padding(.vertical, 8)
        }
        .font(WorkoutDesign.font(.subheadline))
    }

    private func setEntry(_ exercise: Exercise, index: Int, progression: Progression, entry: WorkoutEntry) -> some View {
        let target = progression.targets.indices.contains(index) ? progression.targets[index] : nil
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text(warmup ? "Warm-up set" : "Set \(index + 1) of \(exercise.sets)")
                    .font(.headline).monospacedDigit().accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if !warmup {
                    PlateProgressMark(completed: index + 1, total: exercise.sets,
                                      tint: Palette.accent, track: Palette.rule, bar: Palette.muted)
                }
            }
            if !warmup, let target {
                setSuggestion(exercise, index: index, progression: progression, target: target)
            }
            // Stack on narrow phones instead of squeezing two numeric text editors.
            Group {
                if textSize >= .xxLarge || gymMode {
                    VStack(spacing: 10) { weightAndReps(exercise) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 12) { weightAndReps(exercise) }
                        VStack(spacing: 10) { weightAndReps(exercise) }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Palette.panelRadius)
                    .strokeBorder(Palette.rule, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            if !warmup {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Good form", isOn: $goodForm)
                    ReservePicker(reserve: $reserve)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.peach, in: .rect(cornerRadius: Palette.fieldRadius))
            }
            setOptions(exercise, entry: entry)
        }
    }

    private func setSuggestion(_ exercise: Exercise, index: Int, progression: Progression, target: SetTargets) -> some View {
        let prior = progression.previousHit.indices.contains(index) ? progression.previousHit[index] : nil
        let priorName = progression.previousHitExercise
        let previousLabel = "Previous set \(index + 1)"
        let distinctLift = priorName.flatMap { $0 == exercise.name ? nil : $0 }
        let previousText = prior.map { setSummary($0, perLeg: distinctLift == nil && exercise.perLeg) }
        let suggestedReps = "\(target.reps) reps\(exercise.perLeg ? " per leg" : "")"
        let profile = store.log.selectedEquipmentProfile
        let equipment = ExerciseEquipment.required(for: exercise)
        let unavailable = ExerciseEquipment.compatibility(exercise, profile: profile) == .unavailable
        let suggestedWeight: Double? = {
            guard let requested = target.weight else { return nil }
            guard let inventory = profile?.loadInventory, let equipment else { return requested }
            return inventory.achievable(requested, equipment: equipment)
        }()
        let noLoad = target.loadUnavailable || (target.weight != nil && suggestedWeight == nil)
        let suggestedSet = suggestedWeight.map { "\(formattedWeight($0)) kg × \(suggestedReps)" } ?? suggestedReps
        let suggestionApplied = Int(reps) == target.reps && (suggestedWeight.map { parseWeight() == $0 } ?? true)
        let showSuggestion = !unavailable && !noLoad
        let reason = progression.message ?? "This uses the starting rep target from your program. There is no logged working set to compare yet."

        return VStack(alignment: .leading, spacing: 10) {
            let columns = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            columns {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LAST TIME")
                        .font(.caption2.weight(.semibold)).tracking(0.7)
                        .foregroundStyle(Palette.muted)
                    if let previousText {
                        Text(previousText)
                            .font(.headline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let distinctLift {
                            Text("From \(distinctLift)")
                                .font(.caption).foregroundStyle(Palette.muted)
                        } else {
                            Text(previousLabel)
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                    } else {
                        Text("No previous set")
                            .font(.subheadline).foregroundStyle(Palette.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider().overlay(Palette.rule)

                VStack(alignment: .leading, spacing: 4) {
                    Text("SUGGESTED")
                        .font(.caption2.weight(.semibold)).tracking(0.7)
                        .foregroundStyle(Palette.muted)
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(showSuggestion ? suggestedSet : suggestedReps)
                                .font(.headline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if showSuggestion && suggestionApplied {
                                Label("Using suggestion", systemImage: "checkmark.circle.fill")
                                    .font(.caption).foregroundStyle(Palette.coachSuccess)
                            }
                        }
                        Spacer(minLength: 0)
                        if showSuggestion && !suggestionApplied {
                            Button {
                                if let targetWeight = suggestedWeight { weight = formattedWeight(targetWeight) }
                                reps = String(target.reps)
                            } label: {
                                Text("Use")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minWidth: 52, minHeight: 44)
                                    .foregroundStyle(Palette.actionInk)
                                    .background(Palette.action, in: .capsule)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Use suggested set, \(suggestedSet)")
                            .accessibilityHint("Fills the editor. Review the values before logging.")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Palette.panelRadius)
                    .strokeBorder(Palette.rule, lineWidth: 1)
                    .allowsHitTesting(false)
            }

            if unavailable {
                Text("Equipment unavailable here. Review a replacement or change location.").font(.caption).foregroundStyle(Palette.muted)
            } else if noLoad {
                Text("No listed load is at or below the target. Review your equipment or enter a weight manually.").font(.caption).foregroundStyle(Palette.muted)
            } else if target.adjustedForEquipment || suggestedWeight != target.weight {
                Text("Adjusted down to a listed load at \(profile?.name ?? "this location").").font(.caption).foregroundStyle(Palette.muted)
            }

            DisclosureGroup {
                Text(reason)
                    .foregroundStyle(Palette.muted)
                if !progression.previous.isEmpty, progression.previous.map(\.id) != progression.previousHit.map(\.id) {
                    Text("The reference comes from a different session for the same exercise.")
                        .foregroundStyle(Palette.muted)
                        .padding(.top, 4)
                }
                if store.log.activeProvider != nil, (store.log.coachPrivacy ?? CoachPrivacy()).workouts {
                    Button {
                        openCoach(prompt: "Help me update the weight and rep suggestion for the exercise selected in my workout logger. Ask what I want to change, then prepare the action for my review.", exercise: exercise)
                    } label: {
                        Label("Update suggestion with Coach", systemImage: "pencil")
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .accessibilityHint("Opens a message to Coach; saving changes requires your review")
                }
                if store.log.activeProvider != nil, (store.log.coachPrivacy ?? CoachPrivacy()).workouts {
                    Button {
                        openCoach(prompt: "Explain the suggested working set for the exercise selected in my workout logger. Use my shared training context. Do not change anything.", exercise: exercise)
                    } label: {
                        Label("Ask Coach about this suggestion", systemImage: "bubble.left.and.bubble.right")
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .accessibilityHint("Opens an editable message to Coach")
                }
            } label: {
                Text("Why this suggestion?")
                    .frame(minHeight: 44, alignment: .leading)
            }
        }
        .font(.subheadline)
    }

    private func openCoach(prompt: String? = nil, exercise: Exercise? = nil) {
        focused = nil
        coachPrompt = prompt
        coachLoggerTarget = nil
        if let exercise, let workoutID = store.log.active?.id {
            coachLoggerTarget = CoachLoggerTarget(workoutID: workoutID, exerciseID: exercise.id)
        }
        coachWasPresented = true
        store.coachLoggerVisible = true
        showCoach = true
    }

    @ViewBuilder
    private func weightAndReps(_ exercise: Exercise) -> some View {
        input("Weight", unit: "kg", prompt: "—", value: $weight, field: .weight, weightStep: exercise.weightIncrementKg)
        input("Reps", unit: exercise.perLeg ? "per leg" : nil,
              prompt: "—", value: $reps, field: .reps)
    }

    private func input(_ label: String, unit: String?, prompt: String, value: Binding<String>, field: Field, weightStep: Double = 2.5) -> some View {
        let values = WorkoutSetInput(reps: reps, weight: weight)
        let error = field == .reps ? values.repsError : values.weightError
        let adjustmentLabel = unit.map { "\(label) \($0)" } ?? label
        return VStack(alignment: .leading, spacing: 6) {
            Text(adjustmentLabel).font(.subheadline.weight(.medium)).foregroundStyle(focused == field ? Palette.accent : Palette.muted).accessibilityHidden(true)
            HStack(alignment: .center, spacing: 6) {
                stepButton("Decrease \(adjustmentLabel)", symbol: "minus", field: field, direction: -1, weightStep: weightStep)
                WorkoutField(title: adjustmentLabel, focused: focused == field,
                             showsTitle: false, activate: { focused = field }) {
                    TextField(label, text: value, prompt: Text(prompt))
                        .textFieldStyle(.plain)
                        .keyboardType(field == .weight ? .decimalPad : .numberPad)
                        .focused($focused, equals: field)
                        .font(.system(gymMode ? .largeTitle : .title, design: .default, weight: .bold)).monospacedDigit()
                        .multilineTextAlignment(.center)
                        .frame(minWidth: 44)
                }
                stepButton("Increase \(adjustmentLabel)", symbol: "plus", field: field, direction: 1, weightStep: weightStep)
            }
            if showError, let error { WorkoutIssue(message: error) }
        }
    }

    private func stepButton(_ label: String, symbol: String, field: Field, direction: Int, weightStep: Double) -> some View {
        Button {
            let values = WorkoutSetInput(reps: reps, weight: weight)
            if field == .weight {
                weight = formattedWeight(min(10_000, max(0, (values.parsedWeight ?? 0) + weightStep * Double(direction))))
            } else {
                reps = String(min(999, max(1, (values.parsedReps ?? 0) + direction)))
            }
        } label: {
            Image(systemName: symbol)
                .font(.headline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 44, minHeight: gymMode ? 56 : 44)
                .background(Palette.insetSurface, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func select(_ exercise: Exercise, entry: WorkoutEntry) {
        if selected != exercise.id {
            warmupBase = nil
            optionsExpanded = false
        }
        selected = exercise.id
        selectedSetIDs = entry.visibleSets(for: exercise).map(\.id)
        showError = false
        let next = entry.nextSetInput(for: exercise)
        inputDefaults = next
        warmup = next.warmup ?? false
        goodForm = next.goodForm ?? true
        reserve = nil
        weight = next.weightKg.map(formattedWeight) ?? ""
        reps = next.reps.map(String.init) ?? ""
    }

    private func nextExercise(in entry: WorkoutEntry) -> Exercise? {
        entry.recommendedNextExercise
    }

    private func parseWeight() -> Double? {
        Double(weight.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private func formattedWeight(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    private func hasPlannedPlacement(_ placement:String) -> Bool {
        guard let active = store.log.active else { return false }
        return store.log.programs.first(where:{$0.id == active.programID})?.steps
            .first(where:{$0.id == active.session.id})?.exercises.contains(where:{$0.id == placement}) == true
    }

    private func hasMatchingPlannedPlacement(_ exercise: Exercise) -> Bool {
        guard let active = store.log.active else { return false }
        return store.log.programs.first(where: { $0.id == active.programID })?.steps
            .first(where: { $0.id == active.session.id })?.exercises
            .contains(where: { $0.id == exercise.id && $0.exerciseID == exercise.exerciseID }) == true
    }

    private func saveTool(_ action: CoachAction) throws {
        let log = try action.applying(to:store.log).0
        guard store.commit(log) else { throw FileFormatError.message(store.error ?? "Couldn’t save this change.") }
    }

    private func logSet(for exercise: Exercise, workoutID: UUID, expectedSetIDs: [UUID]) {
        guard let entry = store.log.active, entry.id == initializedWorkoutID else { return }
        guard entry.id == workoutID, selected == exercise.id,
              entry.session.exercises.first(where: { $0.id == exercise.id })?.exerciseID == exercise.exerciseID,
              entry.visibleSets(for: exercise).map(\.id) == expectedSetIDs else {
            focused = nil
            refreshAfterCoach()
            showStaleSet = true
            return
        }
        let input = WorkoutSetInput(reps: reps, weight: weight)
        guard input.isValid, let count = input.parsedReps else {
            showError = true
            focused = input.repsError != nil ? .reps : .weight
            WorkoutAccessibility.announce(input.repsError ?? input.weightError ?? "Check the set values")
            return
        }
        let amount = input.parsedWeight
        focused = nil
        let set = WorkingSet(reps: count, weight: amount,  isWarmup: warmup, goodForm: goodForm)
        #if WORKOUT_TEST
        let testSetStart = ContinuousClock.now
        #endif
        guard store.update({ $0.record(set, for: exercise.id, at: .now, reportedRIR: warmup ? nil : reserve) }) else { return }
        #if WORKOUT_TEST
        TestLabState.shared.record(.setSave, since: testSetStart)
        #endif
        reserve = nil
        if !warmup { warmupBase = nil }
        guard let updated = store.log.active else { return }
        WorkoutAccessibility.announce(warmup ? "Warm-up logged" : "Set logged for \(exercise.name)")
        if !set.isWarmup, let partner = updated.nextSupersetExercise(after: exercise) {
            select(partner, entry: updated)
        } else if updated.workingSets(for: exercise).count < exercise.sets {
            select(exercise, entry: updated)
        } else if let next = nextExercise(in: updated) {
            select(next, entry: updated)
        } else {
            selected = nil
        }
    }

}

struct FinishWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let entry: WorkoutEntry
    var prefill: CoachAction?
    var showReceipt = false
    let onFinish: () -> Void
    @State private var completed: WorkoutEntry?
    @State private var energy = 0
    @State private var soreness = 0
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                if let completed {
                    Section {
                        Label("Workout saved", systemImage: "checkmark.circle.fill").font(.title2.bold())
                        WorkoutRecapView(entry: completed, log: store.log)
                    }
                    Button("Back to Today", action: onFinish).buttonStyle(PrimaryButton())
                } else {
                Section {
                    LabeledContent("Planned sets logged", value: "\(entry.requiredSetsLogged)/\(entry.session.setCount)")
                    if entry.requiredSetsLogged < entry.session.setCount {
                        Text("Finishing early saves your logged sets and moves the cycle forward.")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                if !showReceipt { Section { WorkoutRecapView(entry:store.log.active ?? entry,log:store.log) } }
                Section("Recovery check-in") {
                    rating("Energy", detail: "1 = very low · 5 = very high", value: $energy)
                    rating("Soreness", detail: "1 = none · 5 = very sore", value: $soreness)
                }
                if let saveError { WorkoutIssue(message: saveError) }
                Button("Save workout", systemImage: "checkmark") {
                    guard store.log.active?.id == entry.id else { saveError = "This workout changed. Reopen the finish screen."; return }
                    let saved = store.update { log in
                        log.noteRecovery(energy: energy == 0 ? nil : energy, soreness: soreness == 0 ? nil : soreness)
                        log.finish()
                    }
                    if saved && store.log.active == nil {
                        WorkoutAccessibility.announce("Workout saved. Done today.")
                        if showReceipt { completed = store.log.visibleHistory.first { $0.id == entry.id } }
                        if completed == nil { onFinish() }
                    } else {
                        saveError = store.error ?? "The workout could not be saved."
                        store.error = nil
                    }
                }
                .buttonStyle(PrimaryButton())
                .listRowBackground(Palette.surface)
                }
            }
            .onAppear {
                energy = min(5, max(0, prefill?.energy ?? entry.energy ?? entry.session.recoveryDefaults?.energy ?? 0))
                soreness = min(5, max(0, prefill?.soreness ?? entry.soreness ?? entry.session.recoveryDefaults?.soreness ?? 0))
            }
            .workoutFormSurface()
            .navigationTitle(completed == nil ? "Finish workout" : "Workout receipt")
            .interactiveDismissDisabled(completed != nil)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if completed == nil { ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } } }
            }
        }
    }

    private func rating(_ title: String, detail: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { ratingChoices(title, value: value) }
                VStack(alignment: .leading, spacing: 6) { ratingChoices(title, value: value) }
            }
            Button(value.wrappedValue == 0 ? "Not rated" : "Skip \(title.lowercased())") { value.wrappedValue = 0 }
                .disabled(value.wrappedValue == 0)
                .frame(minHeight: 44)
            Text(detail).font(.caption).foregroundStyle(Palette.muted)
        }
    }
    @ViewBuilder
    private func ratingChoices(_ title: String, value: Binding<Int>) -> some View {
        ForEach(1...5, id: \.self) { score in
            Button { value.wrappedValue = score } label: {
                Text(String(score)).font(.headline.monospacedDigit())
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(value.wrappedValue == score ? Palette.onAccent : Palette.ink)
                    .background(value.wrappedValue == score ? Palette.accent : Palette.insetSurface, in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
            }.buttonStyle(.plain)
                .accessibilityLabel("\(title), \(score) of 5")
                .accessibilityAddTraits(value.wrappedValue == score ? .isSelected : [])
        }
    }

}

private struct RestTimer: View {
    let deadline: Date
    let store: WorkoutStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
            let time = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    timerLabel(seconds: seconds, time: time)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) { timerButtons(seconds: seconds) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    timerLabel(seconds: seconds, time: time)
                    controls(seconds: seconds)
                }
            }
            .font(WorkoutDesign.font(.subheadline, bold: true))
            .buttonStyle(.plain)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.peach, in: .rect(cornerRadius: Palette.panelRadius))
            .sensoryFeedback(.success, trigger: seconds == 0) { _, finished in finished }
        }
    }

    private func timerLabel(seconds: Int, time: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(seconds == 0 ? "Rest complete" : "Rest timer", systemImage: "timer")
                .font(WorkoutDesign.font(.footnote))
                .foregroundStyle(Palette.muted)
            if seconds > 0 {
                Text(time)
                    .font(WorkoutDesign.font(.title2, bold: true))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(seconds == 0 ? "Rest complete" : "Rest timer")
        .accessibilityValue(seconds == 0 ? "" : "\(seconds / 60) minutes, \(seconds % 60) seconds")
    }

    private func controls(seconds: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { timerButtons(seconds: seconds) }
            VStack(alignment: .leading, spacing: 4) { timerButtons(seconds: seconds) }
        }
    }

    @ViewBuilder
    private func timerButtons(seconds: Int) -> some View {
        if seconds > 0 {
            Button { store.update { $0.adjustRest(by: -15, at: .now) } } label: {
                Text("−15s").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Subtract 15 seconds")
            Button { store.update { $0.adjustRest(by: 15, at: .now) } } label: {
                Text("+15s").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Add 15 seconds")
        }
        Button { store.update { $0.stopRest() } } label: {
            Text(seconds == 0 ? "Done" : "Skip")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .foregroundStyle(Palette.accent)
        .accessibilityLabel(seconds == 0 ? "Dismiss rest timer" : "Skip rest")
    }
}
#endif
