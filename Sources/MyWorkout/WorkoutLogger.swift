#if os(iOS)
import WorkoutCore
import SwiftUI

struct WorkoutLoggerDraft {
    let workoutID: UUID
    let exerciseID: String?
    let loggedSetIDs: [UUID]
    let inputDefaults: WorkoutSetDefaults
    let weight: String
    let reps: String
    let goodForm: Bool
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
    @State private var warmup = false
    @State private var warmupBase: Double?
    @State private var swapExercise: Exercise?
    @State private var showError = false
    @State private var showFinish = false
    @State private var addExercise = false
    @State private var optionsExpanded = false
    @State private var confirmDiscard = false
    @State private var removingExercise: Exercise?
    @State private var initializedWorkoutID: UUID?
    @State private var consumedInitialIntent = false
    @State private var showCoach = false
    @State private var coachPrompt: String?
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
        .onAppear { initializeLogger() }
        .onChange(of: store.log.active?.id) { old, _ in
            if let old, store.log.unfinishedWorkouts.contains(where:{$0.id == old}) { store.cachedLoggerDrafts[old] = currentDraft(workoutID:old) }
            initializedWorkoutID = nil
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
            CoachView(store: store, close: { showCoach = false }, initialPrompt:coachPrompt)
        }
        .sheet(item: $coachScreen, onDismiss: {
            coachScreenWasPresented = false
            refreshAfterCoach()
            presentCoachRequest()
        }) { request in
            CoachScreenView(store: store, request: request)
                .onAppear { store.reportCoachNavigation(request) }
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
            if let entry = store.log.active {
                FinishWorkoutSheet(store: store, entry: entry) { dismiss() }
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
                    try saveTool(CoachAction.exerciseNote(note,exercise:placement,permanent:hasPlannedPlacement(placement)))
                }
            }
    }

    private func initializeLogger() {
        guard let entry = store.log.active, initializedWorkoutID != entry.id else { return }
        initializedWorkoutID = entry.id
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
                                                         goodForm: goodForm, warmup: warmup, warmupBase: warmupBase,
                                                         optionsExpanded: optionsExpanded)
        }
        if let draft = store.workoutLoggerDraft { store.cachedLoggerDrafts[draft.workoutID] = draft }
        dismiss()
    }

    private func currentDraft(workoutID:UUID) -> WorkoutLoggerDraft {
        WorkoutLoggerDraft(workoutID:workoutID,exerciseID:selected,loggedSetIDs:selectedSetIDs,inputDefaults:inputDefaults,
            weight:weight,reps:reps,goodForm:goodForm,warmup:warmup,warmupBase:warmupBase,optionsExpanded:optionsExpanded)
    }

    private func presentCoachRequest() {
        guard !store.coachOverlayPresented, !coachScreenWasPresented, swapExercise == nil, defaultsTarget == nil, !addExercise, !showFinish, !confirmDiscard, utility == nil, removingExercise == nil else { return }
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
            Page {
                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.session.focus).font(.subheadline.weight(.semibold))
                    ProgressView(value: Double(entry.requiredSetsLogged), total: Double(max(1,entry.session.setCount)))
                        .tint(Palette.accent)
                        .accessibilityLabel("Workout progress")
                        .accessibilityValue("\(entry.requiredSetsLogged) of \(entry.session.setCount) planned working sets")
                    HStack {
                        Text("\(entry.requiredSetsLogged) of \(entry.session.setCount) planned sets")
                            .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                        GlossaryInfo(id: "workingset")
                    }
                }
                .padding(14)
                .background(Palette.lilac, in: .rect(cornerRadius: 16))

                if let note = entry.note, !note.isEmpty { Label(note,systemImage:"note.text").font(.subheadline).lineLimit(3) }
                if entry.isDeload {
                    HStack {
                        Label("Deload session", systemImage: "leaf").font(.subheadline.bold())
                        GlossaryInfo(id: "deload")
                    }
                }
                if let note = entry.session.note {
                    Text(note).font(.subheadline).foregroundStyle(Palette.muted)
                }

                if entry.session.exercises.isEmpty {
                    ContentUnavailableView("No exercises in this session",systemImage:"dumbbell",description:Text("Add an exercise to continue, or discard this session. Your program is unchanged."))
                }
                VStack(spacing: 9) {
                    ForEach(entry.session.exercises) { exercise in
                        exerciseCard(exercise, entry: entry)
                            .id(exercise.id)
                    }
                }

                Button("Add exercise", systemImage: "plus") { addExercise = true }
                    .buttonStyle(.bordered)
                if entry.requiredSetsLogged > 0 && !entry.isDeload {
                    optionalCore(entry)
                }


            }
            .onChange(of: selected) { _, next in
                guard let next else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    proxy.scrollTo(next, anchor: .top)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                GlassDock {
                    VStack(alignment:.leading,spacing:4) {
                        if textSize.isAccessibilitySize { Text(entry.session.name).font(.headline).accessibilityAddTraits(.isHeader).padding(.horizontal,8) }
                    HStack(spacing: 12) {
                        Button { closeLogger() } label: {
                            Image(systemName: "chevron.down").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close and keep workout")
                        if !textSize.isAccessibilitySize {
                            Text(entry.session.name).font(.headline).accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 5)
                        Button("Ask Coach", systemImage: "bubble.left.and.bubble.right") {
                            focused = nil
                            coachPrompt = nil
                            coachWasPresented = true
                            store.coachLoggerVisible = true
                            showCoach = true
                        }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        Menu {
                            Section("Session") {
                            Button("Workout notes",systemImage:"note.text") { focused = nil; utility = .workoutNote(entry.id) }
                            Button("Equipment", systemImage: "dumbbell") { focused = nil; utility = .equipment }
                            }
                            Section("Tools & preferences") {
                            Button("Switch program",systemImage:"arrow.left.arrow.right") { focused = nil; utility = .programs }
                            Button("Plate calculator",systemImage:"scalemass") { focused = nil; utility = .plates(parseWeight()) }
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
                            Image(systemName: "ellipsis.circle").font(.title3).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Workout options")
                        Button("Finish") {
                            focused = nil
                            showFinish = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                        .disabled(entry.requiredSetsLogged == 0)
                    }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                }
                .padding(.horizontal, 16).padding(.vertical, 5)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focused == nil, let deadline = store.log.restDeadline {
                    RestTimer(deadline: deadline, store: store)
                }
            }
        }
    }

    @ViewBuilder
    private func optionalCore(_ entry: WorkoutEntry) -> some View {
        let available = TrainingPlan.optionalCore.filter { option in
            !entry.session.exercises.contains { !option.keys.isDisjoint(with: $0.keys) }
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

    private func exerciseCard(_ exercise: Exercise, entry: WorkoutEntry) -> some View {
        let saved = entry.visibleSets(for: exercise)
        let working = entry.workingSets(for: exercise)
        let complete = working.count == exercise.sets
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                focused = nil
                if selected == exercise.id {
                    selected = nil
                } else {
                    select(exercise, entry: entry)
                }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(complete ? Palette.ink : Palette.muted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(exercise.name).font(.headline)
                        ExerciseMuscles(exercise: exercise)
                        if exercise.isExtra == true { Text("Extra").font(.caption.weight(.bold)).foregroundStyle(Palette.accent) }
                        Text(exercise.target).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                        if let partner = entry.supersetPartner(for: exercise) {
                            Label("Superset with \(partner.name)", systemImage: "link")
                                .font(.caption.weight(.semibold)).foregroundStyle(Palette.accent)
                        }
                    }
                    Spacer(minLength: 4)
                    Text("\(working.count)/\(exercise.sets)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .accessibilityLabel("\(working.count) of \(exercise.sets) sets")
                    Image(systemName: selected == exercise.id ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 13)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(selected == exercise.id ? "Expanded" : "Collapsed")
            .accessibilityHint("Shows logged sets, targets and exercise tools")
            if ExerciseCatalog.muscleCaption(for: exercise) == nil {
                ExerciseMuscles(exercise: exercise, store: store, sessionID: entry.session.id)
                    .padding(.leading, 35).padding(.bottom, 8)
            }

            if selected == exercise.id {
                WorkoutVideoButton(store: store, exercise: exercise.name)
                if let note = exercise.note, !note.isEmpty { Label(note,systemImage:"note.text").font(.subheadline).lineLimit(3).padding(.vertical,8) }
                Divider().overlay(Palette.rule)
                VStack(alignment: .leading, spacing: 10) {
                    let progression = store.log.progression(for: exercise, deload: entry.isDeload)
                    if !progression.previous.isEmpty {
                        Text("Last logged: \(progression.previousExercise ?? exercise.name)")
                            .font(.caption.weight(.bold))
                        if !complete && progression.previous.indices.contains(working.count) {
                            Text("Set \(working.count + 1) last time: \(setSummary(progression.previous[working.count], perLeg: exercise.perLeg))")
                                .font(.caption).foregroundStyle(Palette.muted)
                        } else {
                            Text(progression.previous.map { setSummary($0, perLeg: exercise.perLeg) }.joined(separator: " / "))
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                    if let message = progression.message {
                        Text(message).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
                    }
                    Menu {
                        Section("Exercise") {
                        Button("Configure Superset", systemImage: "link") { focused = nil; utility = .superset(exercise.id) }
                            .disabled(!saved.isEmpty)
                        if saved.isEmpty {
                            Button("Swap exercise",systemImage:"arrow.left.arrow.right") { focused = nil; swapExercise = exercise }
                        }
                        Button("Exercise notes",systemImage:"note.text") { focused = nil; utility = .exerciseNote(entry.id,exercise.id) }
                        }
                        Section("Tools & coaching") {
                        Button("Ask Coach about this exercise",systemImage:"sparkles") {
                            focused = nil
                            coachPrompt = "Review my active exercise \(exercise.name), exercise ID \(exercise.exerciseID.uuidString), placement ID \(exercise.id). Use my logged sets, next-set plan, notes and preferences to suggest a practical next step. Ask before changing anything."
                            coachWasPresented = true
                            store.coachLoggerVisible = true
                            showCoach = true
                        }
                        Button("Plate calculator",systemImage:"scalemass") { focused = nil; utility = .plates(parseWeight()) }
                        Button("Exercise defaults",systemImage:"slider.horizontal.3") {
                            focused = nil
                            defaultsTarget = DefaultsTarget(exercise:exercise)
                        }
                        Toggle("Automatic rest after a set",isOn:Binding(get:{exercise.automaticRest != false},set:{ enabled in
                            do { try saveTool(CoachAction.automaticRest(enabled,exercise:exercise.id,permanent:hasPlannedPlacement(exercise.id))) }
                            catch { store.error = error.localizedDescription }
                        }))
                        }
                        Section {
                            Button("Remove from this session",systemImage:"minus.circle",role:.destructive) { focused = nil; removingExercise = exercise }
                        }
                    } label: {
                        Label("Exercise tools",systemImage:"ellipsis.circle").font(.subheadline.weight(.semibold)).frame(minHeight:44)
                    }
                    .accessibilityHint("Notes, plate calculator, rest timer, defaults and Coach")

                    ForEach(saved.indices, id: \.self) { index in
                        HStack {
                            Text(saved[index].isWarmup ? "Warm-up" : "Set \(saved[0...index].filter { !$0.isWarmup }.count)").fontWeight(.semibold)
                            Spacer(minLength: 5)
                            Text(setSummary(saved[index], perLeg: exercise.perLeg)).monospacedDigit()
                        }
                        .font(.subheadline)
                    }

                    if !complete {
                        let workingLoad = store.log.warmupWorkingLoad(for: exercise, in: entry, entered: warmupBase ?? parseWeight())
                        let warmups = store.log.warmupTargets(for: exercise, load: workingLoad)
                        let warmupIndex = saved.filter(\.isWarmup).count
                        if working.isEmpty && warmups.indices.contains(warmupIndex) {
                            let target = warmups[warmupIndex]
                            Button("Use warm-up \(warmupIndex + 1): \(target.reps) reps at \(target.weight?.formatted() ?? "0") kg",
                                   systemImage: "flame") {
                                warmupBase = workingLoad
                                warmup = true
                                weight = target.weight?.formatted(.number.grouping(.never)) ?? ""
                                reps = String(target.reps)
                            }
                            .font(.subheadline.weight(.semibold))
                        } else if working.isEmpty && exercise.category == .compound && warmups.isEmpty {
                            Text("Enter your intended working weight to see lighter warm-up sets.")
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        Text("Recommended \(exercise.repRecommendation) reps").font(.subheadline.weight(.medium))
                        if !warmup, let count = Int(reps), count > 0 {
                            let estimate = exercise.estimatedRIR(completedReps: count)
                            Text("Estimated RIR: \(estimate == 3 ? "3+" : String(estimate))")
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        setEntry(exercise, number: working.count + 1)
                        DisclosureGroup("Set options", isExpanded: $optionsExpanded) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Set types and effort").font(.caption)
                                    GlossaryInfo(id: "warmup")
                                    GlossaryInfo(id: "goodform")
                                    GlossaryInfo(id: "perleg")
                                }
                                Toggle(isOn: $warmup) { Label("Warm-up set", systemImage: "flame") }
                                if !warmup {
                                    Toggle(isOn: $goodForm) { Label("Good form", systemImage: "checkmark.shield") }
                                }
                            }.padding(.top, 6)
                        }
                        .font(.subheadline)
                    }

                    if !saved.isEmpty {
                        Button("Undo last set") {
                            focused = nil
                            store.update { $0.undoSet(for: exercise.id) }
                            if let updated = store.log.active { select(exercise, entry: updated) }
                        }
                        .font(.caption.weight(.bold))
                        .frame(minHeight:44)
                .padding(.vertical, 7)
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 13)
        .background(Palette.surface, in: .rect(cornerRadius: 15))
        .overlay {
            if selected == exercise.id {
                RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.lilac, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func setEntry(_ exercise: Exercise, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(warmup ? "Warm-up" : "Set \(number)").font(.subheadline.weight(.bold))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 8) {
                    weightAndReps(exercise)
                    Button { logSet(for: exercise) } label: {
                        Image(systemName: "checkmark").font(.headline).frame(width: 48, height: 46)
                    }
                    .buttonStyle(SetCheckButton())
                    .accessibilityLabel(warmup ? "Log warm-up" : "Log set \(number)")
                }
                VStack(alignment: .leading, spacing: 8) {
                    weightAndReps(exercise)
                    Button(warmup ? "Log warm-up" : "Log set \(number)", systemImage: "checkmark") {
                        logSet(for: exercise)
                    }
                    .buttonStyle(PrimaryButton())
                }
            }
            if showError {
                Text("Enter whole reps and a valid weight, or leave weight blank.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private func weightAndReps(_ exercise: Exercise) -> some View {
        input("Weight (kg)", prompt: "Optional", value: $weight, field: .weight)
        input(exercise.perLeg ? "Reps per leg" : "Reps", prompt: "Enter reps", value: $reps, field: .reps)
    }

    private func input(_ label: String, prompt: String, value: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
            TextField(label, text: value, prompt: Text(prompt))
                .accessibilityLabel(label)
                .keyboardType(field == .weight ? .decimalPad : .numberPad)
                .focused($focused, equals: field)
                .font(.body.monospacedDigit())
                .padding(10)
                .frame(minHeight: 44)
                .background(Palette.paper, in: .rect(cornerRadius: 9))
        }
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
        weight = next.weightKg?.formatted(.number.grouping(.never).precision(.fractionLength(0...6))) ?? ""
        reps = next.reps.map(String.init) ?? ""
    }

    private func nextExercise(in entry: WorkoutEntry) -> Exercise? {
        entry.recommendedNextExercise
    }

    private func parseWeight() -> Double? {
        Double(weight.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private func hasPlannedPlacement(_ placement:String) -> Bool {
        guard let active = store.log.active else { return false }
        return store.log.programs.first(where:{$0.id == active.programID})?.steps
            .first(where:{$0.id == active.session.id})?.exercises.contains(where:{$0.id == placement}) == true
    }

    private func saveTool(_ action: CoachAction) throws {
        let log = try action.applying(to:store.log).0
        guard store.commit(log) else { throw FileFormatError.message(store.error ?? "Couldn’t save this change.") }
    }

    private func logSet(for exercise: Exercise) {
        guard store.log.active?.id == initializedWorkoutID else { return }
        let weightText = weight.trimmingCharacters(in: .whitespaces)
        let amount = parseWeight()
        guard let count = Int(reps.trimmingCharacters(in: .whitespaces)), (1...999).contains(count),
              weightText.isEmpty || (amount.map { $0.isFinite && (0...10_000).contains($0) } ?? false) else {
            showError = true
            return
        }
        focused = nil
        let set = WorkingSet(reps: count, weight: amount,  isWarmup: warmup, goodForm: goodForm)
        #if WORKOUT_TEST
        let testSetStart = ContinuousClock.now
        #endif
        guard store.update({ $0.record(set, for: exercise.id, at: .now) }) else { return }
        #if WORKOUT_TEST
        TestLabState.shared.record(.setSave, since: testSetStart)
        #endif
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

private struct SetCheckButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Palette.paper)
            .background(Palette.accent.opacity(configuration.isPressed ? 0.74 : 1), in: .rect(cornerRadius: 11))
    }
}

struct FinishWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let entry: WorkoutEntry
    var prefill: CoachAction?
    let onFinish: () -> Void
    @State private var energy = 0
    @State private var soreness = 0
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Planned sets logged", value: "\(entry.requiredSetsLogged)/\(entry.session.setCount)")
                    if entry.requiredSetsLogged < entry.session.setCount {
                        Text("Finishing early saves your logged sets and moves the cycle forward.")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                Section { WorkoutRecapView(entry:store.log.active ?? entry,log:store.log) }
                Section("Recovery check-in") {
                    rating("Energy", detail: "1 = very low · 5 = very high", value: $energy)
                    rating("Soreness", detail: "1 = none · 5 = very sore", value: $soreness)
                }
                if let saveError { Text(saveError).foregroundStyle(.red) }
                Button("Save workout", systemImage: "checkmark") {
                    guard store.log.active?.id == entry.id else { saveError = "This workout changed. Reopen the finish screen."; return }
                    let saved = store.update { log in
                        log.noteRecovery(energy: energy == 0 ? nil : energy, soreness: soreness == 0 ? nil : soreness)
                        log.finish()
                    }
                    if saved && store.log.active == nil {
                        onFinish()
                    } else {
                        saveError = store.error ?? "The workout could not be saved."
                        store.error = nil
                    }
                }
                .fontWeight(.bold)
            }
            .onAppear {
                energy = min(5, max(0, prefill?.energy ?? entry.energy ?? entry.session.recoveryDefaults?.energy ?? 0))
                soreness = min(5, max(0, prefill?.soreness ?? entry.soreness ?? entry.session.recoveryDefaults?.soreness ?? 0))
            }
            .navigationTitle("Finish workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
            }
        }
    }

    private func rating(_ title: String, detail: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            Picker(title, selection: value) {
                Text("Skip").tag(0)
                ForEach(1...5, id: \.self) { Text(String($0)).tag($0) }
            }.workoutAdaptivePicker()
            Text(detail).font(.caption).foregroundStyle(Palette.muted)
        }
    }
}

private struct RestTimer: View {
    let deadline: Date
    let store: WorkoutStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
            ViewThatFits(in: .horizontal) {
                HStack {
                    timerLabel(seconds)
                    Spacer(minLength: 9)
                    controls(seconds)
                }
                VStack(alignment: .leading, spacing: 5) {
                    timerLabel(seconds)
                    HStack {
                        Spacer()
                        controls(seconds)
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 17)
            .padding(.vertical, 7)
            .background {
                GlassDock { Color.clear }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 5)
            .sensoryFeedback(.success, trigger: seconds == 0) { _, finished in finished }
        }
    }

    private func timerLabel(_ seconds: Int) -> some View {
        let time = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
        return Label(seconds == 0 ? "Rest complete" : "Rest \(time)", systemImage: "timer")
            .monospacedDigit()
            .fixedSize()
    }

    private func controls(_ seconds: Int) -> some View {
        HStack(spacing: 3) {
            if seconds > 0 {
                Button("−15s") { store.update { $0.adjustRest(by: -15, at: .now) } }
                    .accessibilityLabel("Subtract 15 seconds")
                Button("+15s") { store.update { $0.adjustRest(by: 15, at: .now) } }
                    .accessibilityLabel("Add 15 seconds")
            }
            Button(seconds == 0 ? "Done" : "Skip") { store.update { $0.stopRest() } }
        }
        .buttonStyle(TimerButton())
        .fixedSize()
    }
}

private struct TimerButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 44, minHeight: 44)
            .padding(.horizontal, 3)
            .background(Palette.surface.opacity(configuration.isPressed ? 0.55 : 0.92), in: .rect(cornerRadius: 9))
    }
}
#endif
