#if os(iOS)
import WorkoutCore
import SwiftUI

struct ProgramEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Program
    let store: WorkoutStore

    init(program: Program, store: WorkoutStore) {
        _draft = State(initialValue: program)
        self.store = store
    }

    var body: some View {
        NavigationStack {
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
                    ForEach($draft.steps) { $step in
                        NavigationLink {
                            StepEditor(step: $step)
                        } label: {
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
            }
            .navigationTitle("Edit program")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .confirmationAction) {
                    EditButton()
                    Button("Save") {
                        var saved = draft
                        for index in saved.steps.indices {
                            saved.steps[index].record.touch()
                            saved.steps[index].templateRecord.touch()
                            for lift in saved.steps[index].exercises.indices { saved.steps[index].exercises[lift].record.touch() }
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
}

private struct StepEditor: View {
    @Binding var step: TrainingSession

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
                Section("Exercises") {
                    ForEach($step.exercises) { $exercise in
                        NavigationLink {
                            ExerciseEditor(exercise: $exercise)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(exercise.name)
                                Text(exercise.target).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onMove { step.exercises.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { step.exercises.remove(atOffsets: $0) }
                    if step.exercises.count < 40 {
                        Button("Add exercise", systemImage: "plus") { step.exercises.append(.init("New exercise", 3, 8, 12)) }
                    }
                }
            }
        }
        .navigationTitle(step.isRest ? "Rest step" : "Workout step")
        .toolbar { if !step.isRest { EditButton() } }
    }
}

private struct ExerciseEditor: View {
    @Binding var exercise: Exercise

    var body: some View {
        Form {
            Section("Prescription") {
                TextField("Exercise", text: $exercise.name)
                Picker("Category", selection: $exercise.category) {
                    ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .onChange(of: exercise.category) { old, new in
                    if exercise.restSeconds == old.restSeconds { exercise.restSeconds = new.restSeconds }
                }
                Stepper("\(exercise.sets) working sets", value: $exercise.sets, in: 1...30)
                Stepper("Minimum reps: \(exercise.low)", value: $exercise.low, in: 1...exercise.high)
                Stepper("Maximum reps: \(exercise.high)", value: $exercise.high, in: exercise.low...999)
                Stepper("Rest: \(exercise.restSeconds) seconds", value: $exercise.restSeconds, in: 15...900, step: 5)
                Toggle("Reps per leg", isOn: $exercise.perLeg)
            }
            Section("Muscles trained") {
                ForEach(Muscle.allCases) { muscle in
                    Toggle(muscle.rawValue, isOn: Binding(
                        get: { exercise.muscles.contains(muscle) },
                        set: { included in
                            if included { exercise.muscles.append(muscle) } else { exercise.muscles.removeAll { $0 == muscle } }
                        }
                    ))
                }
            }
        }
        .navigationTitle("Edit exercise")
    }
}
#endif
