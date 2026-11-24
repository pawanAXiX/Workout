#if os(iOS)
import SwiftUI
import WorkoutCore

struct AddExerciseView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let added: (String) -> Void
    @State private var search = ""
    @State private var selected: Exercise?

    private var options: [Exercise] {
        store.log.availableExercises.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(options) { exercise in
                    let existing = store.log.active?.session.exercises.contains {
                        Exercise.key($0.name) == Exercise.key(exercise.name)
                    } == true
                    Button {
                        var filled = exercise
                        filled.muscles = ExerciseCatalog.muscles(for: exercise)
                        selected = filled
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(exercise.name).foregroundStyle(Palette.ink)
                            if ExerciseCatalog.muscleCaption(for: exercise) == nil {
                                Text("Set muscles").font(.footnote).foregroundStyle(Palette.muted)
                            } else { ExerciseMuscles(exercise: exercise) }
                            if existing { Text("Already in this workout").font(.caption).foregroundStyle(Palette.muted) }
                        }
                    }
                    .disabled(existing)
                }
                let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
                if !options.contains(where: { Exercise.key($0.name) == Exercise.key(trimmed) }) {
                    Button("Create custom exercise", systemImage: "plus") {
                        selected = Exercise(trimmed, 3, 8, 12)
                    }
                }
            }
            .searchable(text: $search, prompt: "Search exercises")
            .navigationTitle("Add exercise")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(item: $selected) { exercise in
                AddExerciseForm(exercise: exercise, store: store) { id in
                    added(id)
                    dismiss()
                }
            }
        }
    }
}

private struct AddExerciseForm: View {
    @Environment(\.dismiss) private var dismiss
    @State var exercise: Exercise
    let store: WorkoutStore
    let added: (String) -> Void
    @State private var permanent = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Exercise") {
                    TextField("Name", text: $exercise.name)
                    Picker("Category", selection: $exercise.category) {
                        ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .onChange(of: exercise.category) { old, next in
                        if exercise.restSeconds == old.restSeconds { exercise.restSeconds = next.restSeconds }
                    }
                    Toggle("Reps per leg", isOn: $exercise.perLeg)
                    Stepper("\(exercise.sets) sets", value: $exercise.sets, in: 1...30)
                    Stepper("Minimum reps \(exercise.low)", value: $exercise.low, in: 1...exercise.high)
                    Stepper("Maximum reps \(exercise.high)", value: $exercise.high, in: exercise.low...999)
                    Stepper("Rest \(exercise.restSeconds) seconds", value: $exercise.restSeconds, in: 15...900, step: 5)
                }
                Section("Muscles trained") {
                    ForEach(Muscle.allCases) { muscle in
                        Toggle(muscle.rawValue, isOn: Binding(
                            get: { exercise.muscles.contains(muscle) },
                            set: { include in
                                exercise.muscles.removeAll { $0 == muscle }
                                if include { exercise.muscles.append(muscle) }
                            }
                        ))
                    }
                    if exercise.muscles.isEmpty { Text("Select at least one muscle group.").font(.footnote) }
                }
                Toggle("Also add to this program for future workouts", isOn: $permanent)
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .navigationTitle("Exercise details")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        var id: String?
                        if store.update({ id = $0.addExtra(exercise, permanently: permanent) }), let id {
                            added(id)
                        } else {
                            failure = store.error ?? "Already in this workout."
                        }
                    }.disabled(!store.log.canAddExtra(exercise))
                }
            }
        }
    }
}
#endif
