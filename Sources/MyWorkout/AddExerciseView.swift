#if os(iOS)
import SwiftUI
import WorkoutCore

struct AddExerciseView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    var initialSearch = ""
    let added: (String) -> Void
    @State private var search = ""
    @State private var selected: Exercise?
    @State private var creatingCustom = false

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
                        $0.exerciseID == exercise.exerciseID
                    } == true
                    Button {
                        var filled = exercise
                        filled.muscles = ExerciseCatalog.muscles(for: exercise)
                        creatingCustom = false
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
                if options.isEmpty {
                    ContentUnavailableView("No matching exercises", systemImage: "magnifyingglass",
                                           description: Text("Try another search or create a custom exercise."))
                }
                let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
                if !options.contains(where: { Exercise.key($0.name) == Exercise.key(trimmed) }) {
                    Button("Create custom exercise", systemImage: "plus") {
                        creatingCustom = true
                        selected = Exercise(trimmed, 3, 8, 12)
                    }
                }
            }
            .workoutFormSurface()
            .searchable(text: $search, prompt: "Search exercises")
            .navigationTitle("Add exercise")
            .onAppear { if search.isEmpty { search = initialSearch } }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
                if let exercise = selected {
                AddExerciseForm(exercise: exercise, store: store, creatingCustom: creatingCustom) { id in
                    added(id)
                    dismiss()
                }
                }
            }
        }
    }
}

struct AddExerciseForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var exercise: Exercise
    let store: WorkoutStore
    let added: (String) -> Void
    private let creatingCustom: Bool
    @State private var permanent: Bool
    @State private var failure: String?

    init(exercise: Exercise, store: WorkoutStore, permanent: Bool = false, creatingCustom: Bool = false, added: @escaping (String) -> Void) {
        self.store = store
        self.added = added
        self.creatingCustom = creatingCustom
        _exercise = State(initialValue: exercise)
        _permanent = State(initialValue: permanent)
    }

    private var duplicateCustom: Bool {
        creatingCustom && store.log.availableExercises.contains { $0.slug == exercise.slug }
    }

    var body: some View {
        Group {
            Form {
                Section("Exercise") {
                    WorkoutTextField(title: "Exercise Name", text: $exercise.name).disabled(!creatingCustom)
                    Picker("Category", selection: $exercise.category) {
                        ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .disabled(!creatingCustom)
                    .onChange(of: exercise.category) { old, next in
                        if exercise.restSeconds == old.restSeconds { exercise.restSeconds = next.restSeconds }
                    }
                    Stepper("Recommended reps: \(exercise.repRecommendation)", value: Binding(
                        get: { exercise.repRecommendation }, set: { exercise.recommendedReps = $0 }
                    ), in: 1...999)
                    Toggle("Reps per leg", isOn: $exercise.perLeg)
                    Toggle("Machine weights (5 kg steps)", isOn: Binding(
                        get: { exercise.machineWeightIncrement == true },
                        set: { exercise.machineWeightIncrement = $0 ? true : nil; exercise.aiSuggestion = nil }
                    ))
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
                        )).disabled(!creatingCustom)
                    }
                    if exercise.muscles.isEmpty { Text("Select at least one muscle group.").font(.footnote) }
                }
                Toggle("Also add to this program for future workouts", isOn: $permanent)
                if duplicateCustom { Text("This exercise already exists. Choose it from the exercise list.").foregroundStyle(.secondary) }
                if let failure { WorkoutIssue(message: failure) }
            }
            .workoutFormSurface()
            .navigationTitle("Exercise details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        var id: String?
                        if store.update({ id = $0.addExtra(exercise, permanently: permanent) }), let id {
                            added(id)
                        } else {
                            failure = store.error ?? "Already in this workout."
                        }
                    }.disabled(duplicateCustom || !store.log.canAddExtra(exercise))
                }
            }
        }
    }
}
#endif
