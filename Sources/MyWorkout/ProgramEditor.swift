#if os(iOS)
import WorkoutCore
import SwiftUI

struct ProgramEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var textSize
    enum Mode {
        case edit, create, duplicate

        var title: String {
            switch self {
            case .edit: "Edit Program"
            case .create: "Create Program"
            case .duplicate: "Duplicate Program"
            }
        }
    }

    enum Destination: Hashable {
        case step(UUID)
        case exercise(UUID, String)
    }

    @State private var draft: Program
    @State private var path: [Destination]
    @State private var saveError: String?
    @State private var checkingFields = false
    @State private var hasEdits = false
    @State private var activateOnSave = false
    @State private var confirmingDiscard = false
    @FocusState private var nameFocused: Bool
    private let original: Program
    private let mode: Mode
    @State private var removingSteps: [TrainingSession] = []
    private let onSaveDraft: ((Program) throws -> Void)?
    let store: WorkoutStore

    init(program: Program, store: WorkoutStore, mode: Mode = .edit, path: [Destination] = [], onSaveDraft: ((Program) throws -> Void)? = nil) {
        original = program
        self.mode = mode
        _draft = State(initialValue: program)
        _path = State(initialValue: path)
        self.store = store
        self.onSaveDraft = onSaveDraft
    }

    static func newDraft(named name: String = "My Program") -> Program {
        Program(name: name, steps: [.init(name: "Workout", focus: "", exercises: [], isRest: false)])
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section("Program") {
                    WorkoutField(title: "Program name", issue: nameIssue, focused: nameFocused, activate: { nameFocused = true }) {
                        TextField("Program name", text: editingDraft.name, prompt: Text("e.g. Strength Cycle"))
                            .textFieldStyle(.plain)
                            .focused($nameFocused)
                    }
                    .onChange(of: nameFocused) { _, focused in
                        if !focused { checkingFields = true }
                    }
                    Stepper("Deload every \(draft.deloadEveryWeeks) weeks", value: editingDraft.deloadEveryWeeks, in: 6...8)
                    Toggle("Skip rest after a closed day", isOn: editingDraft.skipRestAfterClosedDay)
                }
                Section("Gym closures") {
                    DisclosureGroup {
                        ForEach(orderedWeekdays, id: \.self) { day in
                            Toggle(calendar.weekdaySymbols[day - 1], isOn: Binding(
                                get: { draft.closedDays.contains(day) },
                                set: { _ in toggleClosure(day) }
                            ))
                            .disabled(cannotClose(day))
                        }
                    } label: {
                        Text(draft.closedDays.isEmpty ? "Open every day" : orderedWeekdays.filter {
                            draft.closedDays.contains($0)
                        }.map { calendar.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", "))
                            .frame(minHeight: 44)
                    }
                }
                Section("Cycle steps") {
                    ForEach(draft.steps) { step in
                        NavigationLink(value: Destination.step(step.id)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(step.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Unnamed step" : step.name,
                                      systemImage: step.isRest ? "moon" : "dumbbell")
                                if checkingFields, let issue = stepIssue(step) { WorkoutIssue(message: issue) }
                                else if !step.isRest {
                                    Text(step.exercises.isEmpty ? "Add an exercise" : "\(step.exercises.count) exercises")
                                        .font(.footnote).foregroundStyle(Palette.muted)
                                }
                            }
                        }
                    }
                    .onMove { source, destination in
                        draft.steps.move(fromOffsets: source, toOffset: destination)
                        hasEdits = true
                    }
                    .onDelete { offsets in removingSteps = offsets.map { draft.steps[$0] } }
                    if draft.steps.count < 60 {
                        Button("Add workout", systemImage: "plus") {
                            let step = TrainingSession(id: 3, name: "New workout", focus: "", exercises: [], isRest: false)
                            draft.steps.append(step)
                            hasEdits = true
                            path.append(.step(step.id))
                        }
                        Button("Add rest step", systemImage: "moon") {
                            draft.steps.append(TrainingSession(id: 4, name: "Rest", focus: "Recovery", symbol: "moon.zzz", exercises: []))
                            hasEdits = true
                        }
                    }
                }
                if mode != .edit && onSaveDraft == nil {
                    Section {
                        Toggle("Activate After Saving", isOn: $activateOnSave)
                    } footer: {
                        Text("You can switch to this program later. Switching saves any unfinished workout with its program.")
                    }
                }
                if checkingFields && !draft.steps.contains(where: { !$0.isRest }) {
                    WorkoutIssue(message: "Add at least one workout step.")
                }
                if let saveError { WorkoutIssue(message: saveError) }
            }
            .confirmationDialog(
                removingSteps.count == 1 ? "Remove \(removingSteps[0].name)?" : "Remove selected steps?",
                isPresented: Binding(get: { !removingSteps.isEmpty }, set: { if !$0 { removingSteps = [] } }),
                titleVisibility: .visible,
                presenting: removingSteps
            ) { steps in
                Button(steps.count == 1 ? "Remove step" : "Remove steps", role: .destructive) {
                    let ids = Set(steps.map(\.id))
                    draft.steps.removeAll { ids.contains($0.id) }
                    hasEdits = true
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This edits the program draft. Save the program to apply your changes.")
            }
            .navigationDestination(for: Destination.self, destination: destination)
            .navigationTitle(mode.title)
            .workoutFormSurface()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasEdits { confirmingDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    EditButton()
                    Button(onSaveDraft != nil ? "Done" : activateOnSave ? "Save and Activate" : "Save Program", action: save)
                }
            }
            .confirmationDialog("Discard program edits?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled(hasEdits)
    }

    private var editingDraft: Binding<Program> {
        Binding(get: { draft }, set: { value in
            draft = value
            hasEdits = true
        })
    }

    private var nameIssue: String? {
        checkingFields && draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Enter a program name." : nil
    }

    private func stepIssue(_ step: TrainingSession) -> String? {
        if step.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a step name." }
        if !step.isRest && step.exercises.isEmpty { return "Add at least one exercise." }
        if let invalid = step.exercises.first(where: { Exercise.key($0.name).isEmpty || !$0.hasValidPrescription }) {
            return invalid.name.isEmpty ? "Finish the unnamed exercise." : "Check \(invalid.name)."
        }
        return nil
    }

    private func save() {
        checkingFields = true
        saveError = nil
        guard draft.isValid else {
            if let nameIssue {
                nameFocused = true
                WorkoutAccessibility.announce(nameIssue)
            } else if let step = draft.steps.first(where: { stepIssue($0) != nil }) {
                path.append(.step(step.id))
                WorkoutAccessibility.announce(stepIssue(step) ?? "Check the workout step.")
            } else if draft.steps.contains(where: { !$0.isRest }) {
                saveError = "Check your program settings and try again."
            }
            return
        }
        var saved = draft
        for index in saved.steps.indices {
            saved.steps[index].record.touch()
            saved.steps[index].templateRecord.touch()
            for lift in saved.steps[index].exercises.indices { saved.steps[index].exercises[lift].record.touch() }
        }
        if let onSaveDraft {
            do { try onSaveDraft(saved); dismiss() }
            catch { saveError = error.localizedDescription }
            return
        }
        if mode == .edit {
            guard store.log.programs.contains(where: { $0.id == original.id && !$0.record.isDeleted
                && $0.record.updatedAt == original.record.updatedAt }) else {
                saveError = "This program changed while you were editing. Reopen it to see the current version."
                return
            }
        }
        var log = store.log
        log.saveProgram(saved)
        if mode != .edit && activateOnSave { log.switchProgram(to: saved.id) }
        if store.commit(log, reportFailure: false) {
            WorkoutAccessibility.announce(activateOnSave ? "Program saved and activated" : "Program saved")
            dismiss()
        } else {
            saveError = "The program couldn’t be saved. Your changes are still here."
        }
    }

    private var orderedWeekdays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    private func cannotClose(_ day: Int) -> Bool {
        !draft.closedDays.contains(day) && draft.closedDays.count >= 6
    }

    private func toggleClosure(_ day: Int) {
        guard !cannotClose(day) else { return }
        if draft.closedDays.contains(day) { draft.closedDays.remove(day) }
        else { draft.closedDays.insert(day) }
        hasEdits = true
    }

    private var exerciseChoices: [Exercise] {
        var seen = Set<UUID>()
        let saved = store.log.programs.filter { !$0.record.isDeleted }.flatMap(\.steps).flatMap(\.exercises)
        return (draft.steps.flatMap(\.exercises) + saved + store.log.availableExercises)
            .filter { seen.insert($0.exerciseID).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @ViewBuilder
    private func destination(for destination: Destination) -> some View {
        switch destination {
        case .step(let stepID):
            if let index = draft.steps.firstIndex(where: { $0.id == stepID }) {
                StepEditor(step: editingDraft.steps[index], availableExercises: exerciseChoices)
            }
        case .exercise(let stepID, let exerciseID):
            if let step = draft.steps.firstIndex(where: { $0.id == stepID }),
               let exercise = draft.steps[step].exercises.firstIndex(where: { $0.id == exerciseID }) {
                ExerciseEditor(exercise: editingDraft.steps[step].exercises[exercise], context:draft.name + " · " + draft.steps[step].name)
            }
        }
    }
}

private struct StepEditor: View {
    @Binding var step: TrainingSession
    let availableExercises: [Exercise]
    @State private var addingExercise = false

    var body: some View {
        Form {
            Section("Details") {
                WorkoutTextField(title: "Step Name", text: $step.name,
                                 issue: step.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a step name." : nil)
                WorkoutTextField(title: "Focus (Optional)", text: $step.focus)
                WorkoutTextField(title: "Notes (Optional)", text: Binding(
                    get: { step.note ?? "" },
                    set: { step.note = $0.isEmpty ? nil : $0 }
                ), multiline: true)
                if !step.isRest {
                    Picker("Variant", selection: $step.variant) {
                        ForEach(Variant.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                }
            }
            if !step.isRest {
                Section {
                    NavigationLink("Workout logging defaults") {
                        WorkoutDefaultsForm(title: step.name, values: step.setDefaults, recovery: step.recoveryDefaults,
                                            includesRecovery: true) { values, recovery in
                            step.setDefaults = values
                            step.recoveryDefaults = recovery
                        }
                    }
                }
                Section("Exercises") {
                    if step.exercises.isEmpty { WorkoutIssue(message: "Add at least one exercise.") }
                    ForEach(step.exercises) { exercise in
                        NavigationLink(value: ProgramEditor.Destination.exercise(step.id, exercise.id)) {
                            VStack(alignment: .leading) {
                                Text(exercise.name)
                                Text(exercise.target).font(.caption).foregroundStyle(.secondary)
                                if !exercise.hasValidPrescription { WorkoutIssue(message: "Check this prescription.") }
                            }
                        }
                    }
                    .onMove { step.exercises.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { step.exercises.remove(atOffsets: $0) }
                    if step.exercises.count < 40 {
                        Button("Add exercise", systemImage: "plus") { addingExercise = true }
                    }
                }
            }
        }
        .workoutFormSurface()
        .navigationTitle(step.isRest ? "Rest step" : "Workout step")
        .sheet(isPresented: $addingExercise) {
            ProgramExercisePicker(options: availableExercises, existing: step.exercises) { exercise in
                try step.addPlannedExercise(exercise)
            }
        }
        .toolbar { if !step.isRest { EditButton() } }
    }
}

private struct ProgramExercisePicker: View {
    let options: [Exercise]
    let existing: [Exercise]
    let add: (Exercise) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selected: Exercise?
    @State private var creatingCustom = false
    @State private var failure: String?

    private var filtered: [Exercise] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return options.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Create custom exercise", systemImage: "plus.circle") {
                        failure = nil
                        creatingCustom = true
                        selected = Exercise(search.trimmingCharacters(in: .whitespacesAndNewlines), 3, 8, 12)
                    }
                }
                Section("Existing exercises") {
                    ForEach(filtered) { exercise in
                        let alreadyAdded = existing.contains { $0.exerciseID == exercise.exerciseID }
                        Button {
                            var copy = exercise
                            copy.muscles = ExerciseCatalog.muscles(for: exercise)
                            failure = nil
                            creatingCustom = false
                            selected = copy
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(exercise.name).foregroundStyle(Palette.ink)
                                Text(exercise.target).font(.caption).foregroundStyle(Palette.muted)
                                if alreadyAdded {
                                    Text("Already in this workout").font(.caption).foregroundStyle(Palette.muted)
                                }
                            }
                        }.disabled(alreadyAdded)
                    }
                    if filtered.isEmpty {
                        Text("No matching exercises. Create a custom exercise above.")
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
            .workoutFormSurface()
            .searchable(text: $search, prompt: "Search exercises")
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(item: $selected) { initial in
                NavigationStack {
                    if selected != nil {
                        ExerciseEditor(exercise: Binding(get: { selected ?? initial }, set: { selected = $0 }), identityEditable: creatingCustom)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Cancel") { selected = nil }
                                }
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Add") {
                                        guard let exercise = selected else { return }
                                        do {
                                            try add(exercise)
                                            dismiss()
                                        } catch { failure = error.localizedDescription }
                                    }
                                    .disabled(selected.map { !canAdd($0) } ?? true)
                                }
                            }
                            .safeAreaInset(edge: .bottom) {
                                if let failure = failure ?? (selected.map { duplicateCustom($0) } == true ? "This exercise already exists. Choose it from the exercise list." : nil) {
                                    Text(failure).font(.footnote).foregroundStyle(Palette.danger)
                                        .padding().frame(maxWidth: .infinity).background(Palette.paper)
                                }
                            }
                    }
                }
            }
        }
    }

    private func duplicateCustom(_ exercise: Exercise) -> Bool {
        creatingCustom && options.contains { $0.slug == exercise.slug }
    }

    private func canAdd(_ exercise: Exercise) -> Bool {
        !duplicateCustom(exercise) && !Exercise.key(exercise.name).isEmpty && exercise.hasValidPrescription && !exercise.muscles.isEmpty
            && !existing.contains { $0.exerciseID == exercise.exerciseID }
    }
}

private struct ExerciseEditor: View {
    @Binding var exercise: Exercise
    var identityEditable = true
    var context:String? = nil

    var body: some View {
        Form {
            if let context {
                Section {
                    Text(context).font(.subheadline.weight(.semibold))
                    Text("Sets, rep targets and rest apply to this exercise in this program and workout.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Prescription") {
                WorkoutTextField(title: "Exercise Name", text: $exercise.name).disabled(!identityEditable)
                Picker("Category", selection: $exercise.category) {
                    ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .disabled(!identityEditable)
                .onChange(of: exercise.category) { old, new in
                    if exercise.restSeconds == old.restSeconds { exercise.restSeconds = new.restSeconds }
                }
                Stepper("\(exercise.sets) working sets", value: $exercise.sets, in: 1...30)
                Stepper("Minimum reps: \(exercise.low)", value: $exercise.low, in: 1...exercise.high)
                Stepper("Maximum reps: \(exercise.high)", value: $exercise.high, in: exercise.low...999)
                Stepper("Rest: \(exercise.restSeconds) seconds", value: $exercise.restSeconds, in: 15...900, step: 5)
                Stepper("Recommended reps: \(exercise.repRecommendation)", value: Binding(
                    get: { exercise.repRecommendation }, set: { exercise.recommendedReps = $0 }
                ), in: 1...999)
                Toggle("Reps per leg", isOn: $exercise.perLeg)
                Toggle("Machine weights (5 kg steps)", isOn: Binding(
                    get: { exercise.machineWeightIncrement == true },
                    set: { exercise.machineWeightIncrement = $0 ? true : nil; exercise.aiSuggestion = nil }
                ))
                Toggle("Automatic rest after a set",isOn:Binding(get:{exercise.automaticRest != false},set:{exercise.automaticRest = $0}))
            }
            Section("Exercise notes") {
                WorkoutTextField(title: "Notes (Optional)", text: Binding(
                    get: { exercise.note ?? "" }, set: { exercise.note = $0.isEmpty ? nil : $0 }
                ), prompt: "Setup, technique or form cue", multiline: true,
                    issue: (exercise.note?.count ?? 0) > 2_000 ? "Keep notes within 2,000 characters." : nil)
            }
            Section {
                NavigationLink("Exercise logging defaults") {
                    WorkoutDefaultsForm(title: exercise.name, values: exercise.setDefaults) { values, _ in
                        exercise.setDefaults = values
                    }
                }
            }
            Section {
                Text(identityEditable
                     ? "The name, category and muscles are shared across programs. Sets, reps, rest and logging defaults apply to this workout. Completed workouts keep their original details."
                     : "This uses the shared exercise from your library. Set its reps, rest and logging defaults for this workout below.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Muscles trained") {
                if exercise.muscles.isEmpty {
                    Text("Select at least one muscle group.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Muscle.allCases) { muscle in
                    Toggle(muscle.rawValue, isOn: Binding(
                        get: { exercise.muscles.contains(muscle) },
                        set: { included in
                            if included { exercise.muscles.append(muscle) } else { exercise.muscles.removeAll { $0 == muscle } }
                        }
                    )).disabled(!identityEditable)
                }
            }
        }
        .workoutFormSurface()
        .navigationTitle("Edit exercise")
    }
}
#endif
