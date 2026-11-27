#if os(iOS)
import WorkoutCore
import SwiftUI

struct ProgramEditor: View {
    @Environment(\.dismiss) private var dismiss
    enum Destination: Hashable {
        case step(UUID)
        case exercise(UUID, String)
    }

    @State private var draft: Program
    @State private var path: [Destination]
    @State private var saveError: String?
    private let onSaveDraft: ((Program) throws -> Void)?
    let store: WorkoutStore

    init(program: Program, store: WorkoutStore, path: [Destination] = [], onSaveDraft: ((Program) throws -> Void)? = nil) {
        _draft = State(initialValue: program)
        _path = State(initialValue: path)
        self.store = store
        self.onSaveDraft = onSaveDraft
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section("Program") {
                    TextField("Program name", text: $draft.name)
                    Stepper("Deload every \(draft.deloadEveryWeeks) weeks", value: $draft.deloadEveryWeeks, in: 6...8)
                    Toggle("Skip rest after a closed day", isOn: $draft.skipRestAfterClosedDay)
                }
                Section("Gym closed on") {
                    ForEach(1...7, id: \.self) { day in
                        Toggle(Calendar.current.weekdaySymbols[day - 1], isOn: Binding(
                            get: { draft.closedDays.contains(day) },
                            set: { selected in
                                if selected { draft.closedDays.insert(day) } else { draft.closedDays.remove(day) }
                            }
                        ))
                        .disabled(!draft.closedDays.contains(day) && draft.closedDays.count == 6)
                    }
                }
                Section("Cycle steps") {
                    ForEach(draft.steps) { step in
                        NavigationLink(value: Destination.step(step.id)) {
                            Label(step.name, systemImage: step.isRest ? "moon" : "dumbbell")
                        }
                    }
                    .onMove { draft.steps.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { draft.steps.remove(atOffsets: $0) }
                    if draft.steps.count < 60 {
                        Button("Add workout", systemImage: "plus") {
                            let exercise = Exercise("New exercise", 3, 8, 12)
                            draft.steps.append(TrainingSession(id: 3, name: "New workout", focus: "", exercises: [exercise]))
                        }
                        Button("Add rest step", systemImage: "moon") {
                            draft.steps.append(TrainingSession(id: 4, name: "Rest", focus: "Recovery", symbol: "moon.zzz", exercises: []))
                        }
                    }
                }
                if !draft.isValid {
                    Text("Give each step a name and keep at least one workout with a valid exercise.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let saveError { Text(saveError).font(.footnote).foregroundStyle(Palette.danger) }
            }
            .navigationDestination(for: Destination.self, destination: destination)
            .navigationTitle("Edit program")
            .workoutFormSurface()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .confirmationAction) {
                    EditButton()
                    Button(onSaveDraft == nil ? "Save" : "Done") {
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
                        let isNew = !store.log.programs.contains { $0.id == saved.id }
                        store.update {
                            $0.saveProgram(saved)
                            if isNew { $0.switchProgram(to: saved.id) }
                        }
                        if store.error == nil { dismiss() }
                    }.disabled(!draft.isValid)
                }
            }
        }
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
                StepEditor(step: $draft.steps[index], availableExercises: exerciseChoices)
            }
        case .exercise(let stepID, let exerciseID):
            if let step = draft.steps.firstIndex(where: { $0.id == stepID }),
               let exercise = draft.steps[step].exercises.firstIndex(where: { $0.id == exerciseID }) {
                ExerciseEditor(exercise: $draft.steps[step].exercises[exercise], context:draft.name + " · " + draft.steps[step].name)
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
                TextField("Step name", text: $step.name)
                TextField("Focus", text: $step.focus)
                TextField("Notes", text: Binding(
                    get: { step.note ?? "" },
                    set: { step.note = $0.isEmpty ? nil : $0 }
                ), axis: .vertical)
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
                    ForEach(step.exercises) { exercise in
                        NavigationLink(value: ProgramEditor.Destination.exercise(step.id, exercise.id)) {
                            VStack(alignment: .leading) {
                                Text(exercise.name)
                                Text(exercise.target).font(.caption).foregroundStyle(.secondary)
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
                TextField("Exercise", text: $exercise.name).disabled(!identityEditable)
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
                Toggle("Automatic rest after a set",isOn:Binding(get:{exercise.automaticRest != false},set:{exercise.automaticRest = $0}))
            }
            Section("Exercise notes") {
                TextField("Setup, technique or form cue",text:Binding(get:{exercise.note ?? ""},set:{exercise.note = $0.isEmpty ? nil : $0}),axis:.vertical)
                    .lineLimit(3...8)
                if (exercise.note?.count ?? 0) > 2000 { Text("Keep notes within 2,000 characters.").foregroundStyle(Palette.danger) }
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
        .navigationTitle("Edit exercise")
    }
}
#endif
