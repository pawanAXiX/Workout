#if os(iOS)
import SwiftUI
import WorkoutCore

struct HistoricalWorkoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    private let revision: Date
    @State private var draft: WorkoutEntry
    @State private var failure: String?
    @State private var deleting = false

    init(store: WorkoutStore, entry: WorkoutEntry) {
        self.store = store; revision = entry.record.updatedAt
        _draft = State(initialValue: entry)
    }
    var body: some View {
        Form {
            workoutFields
            exerciseFields
            Section {
                Text("Saving recalculates your app's volume, progress, personal records and recommendations. Your current program and cycle position stay as they are.").font(.footnote).foregroundStyle(.secondary)
                if let failure { Text(failure).foregroundStyle(.red) }
                Button("Delete Workout Log", role: .destructive) { deleting = true }
            }
        }
        .navigationTitle("Edit Workout Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
        }
        .confirmationDialog("Delete this workout log and all its recorded sets?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Workout Log", role: .destructive) {
                do {
                    var log = store.log; try log.deleteHistoricalWorkout(draft.id)
                    if store.commit(log) { dismiss() } else { failure = store.error }
                } catch { failure = error.localizedDescription }
            }
        } message: { Text("It will be removed from your app's history and calculations.") }
    }
    private var workoutFields: some View {
            Section("Workout") {
                TextField("Workout Name", text: $draft.session.name)
                DatePicker("Started", selection: $draft.started, in: ...Date.now)
                DatePicker("Finished", selection: Binding(get: { draft.completed ?? draft.started }, set: { draft.completed = $0 }), in: ...Date.now)
                Toggle("Deload", isOn: $draft.isDeload)
                TextField("Notes", text: Binding(get: { draft.note ?? "" }, set: { draft.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                recovery("Energy", value: $draft.energy)
                recovery("Soreness", value: $draft.soreness)
            }
    }
    @ViewBuilder private var exerciseFields: some View {
            if !draft.session.isRest {
                Section("Exercises and Sets") {
                    ForEach(draft.session.exercises) { exercise in
                        NavigationLink {
                            HistoricalExerciseEditor(store: store, workout: $draft, exercise: exercise)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(exercise.name)
                                Text("\(draft.visibleSets(for: exercise).count) sets · \(exercise.target)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink { HistoricalExercisePicker(store: store, workout: $draft) } label: { Label("Add Exercise", systemImage: "plus") }
                }
            }
    }
    private func recovery(_ title: String, value: Binding<Int?>) -> some View {
        Picker(title, selection: Binding(get: { value.wrappedValue ?? 0 }, set: { value.wrappedValue = $0 == 0 ? nil : $0 })) {
            Text("Not Recorded").tag(0)
            ForEach(1...5, id: \.self) { Text("\($0)/5").tag($0) }
        }
    }
    private func save() {
        do {
            var log = store.log
            try log.saveHistoricalWorkout(draft, expectedRevision: revision)
            if store.commit(log) { WorkoutAccessibility.announce("Workout log updated"); dismiss() }
            else { failure = store.error }
        } catch { failure = error.localizedDescription }
    }
}

private struct HistoricalExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @Binding var workout: WorkoutEntry
    @State private var search = ""
    var body: some View {
        List {
            ForEach(store.log.availableExercises.filter { source in
                !workout.session.exercises.contains { $0.exerciseID == source.exerciseID }
                    && (search.isEmpty || source.name.localizedCaseInsensitiveContains(search))
            }) { source in
                Button(source.name) {
                    var exercise = source
                    exercise.record = Record(); exercise.supersetID = nil
                    workout.session.exercises.append(exercise)
                    dismiss()
                }
            }
        }.searchable(text: $search).navigationTitle("Add Exercise")
    }
}

private struct HistoricalExerciseEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @Binding var workout: WorkoutEntry
    @State private var exercise: Exercise
    @State private var failure: String?
    init(store: WorkoutStore, workout: Binding<WorkoutEntry>, exercise: Exercise) {
        self.store = store
        _workout = workout; _exercise = State(initialValue: exercise)
    }
    var body: some View {
        Form {
            Section("Logged Sets") {
                ForEach(workout.visibleSets(for: exercise)) { set in
                    NavigationLink {
                        HistoricalSetEditor(workout: $workout, exercise: exercise, existing: set)
                    } label: { Text(setSummary(set, perLeg: exercise.perLeg)) }
                    .swipeActions {
                        Button("Delete Set", role: .destructive) {
                            do { try workout.deleteSet(set.id, exerciseID: exercise.id) }
                            catch { failure = error.localizedDescription }
                        }
                    }
                }
                NavigationLink { HistoricalSetEditor(workout: $workout, exercise: exercise) } label: { Label("Add Set", systemImage: "plus") }
            }
            Section("Historical Exercise Details") {
                NavigationLink("Change Recorded Movement") {
                    HistoricalMovementPicker(store: store) { source in
                        exercise.definitionID = source.exerciseID; exercise.name = source.name
                        exercise.category = source.category; exercise.muscles = source.muscles; exercise.aliases = []
                    }
                }
                TextField("Display Name", text: $exercise.name)
                Toggle("Reps per Leg", isOn: $exercise.perLeg)
                Stepper("Prescribed Sets: \(exercise.sets)", value: $exercise.sets, in: 1...30)
                Stepper("Minimum Reps: \(exercise.low)", value: $exercise.low, in: 1...999)
                Stepper("Maximum Reps: \(exercise.high)", value: $exercise.high, in: 1...999)
                Picker("Category", selection: $exercise.category) { ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                ForEach(Muscle.allCases) { muscle in
                    Toggle(muscle.rawValue, isOn: Binding(get: { exercise.muscles.contains(muscle) }, set: { selected in
                        exercise.muscles.removeAll { $0 == muscle }; if selected { exercise.muscles.append(muscle) }
                    }))
                }
                TextField("Exercise Notes", text: Binding(get: { exercise.note ?? "" }, set: { exercise.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                Text("These details belong to this recorded workout.").font(.footnote).foregroundStyle(.secondary)
            }
            if let failure { Text(failure).foregroundStyle(.red) }
            Button("Remove Exercise and Its Sets", role: .destructive) {
                do { try workout.deleteExercise(exercise.id); dismiss() } catch { failure = error.localizedDescription }
            }
        }
        .navigationTitle(exercise.name)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Apply Details") {
            guard exercise.hasValidPrescription, !exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !exercise.muscles.isEmpty,
                  let index = workout.session.exercises.firstIndex(where: { $0.id == exercise.id }) else { failure = "Enter a name, valid targets and at least one target muscle."; return }
            workout.session.exercises[index] = exercise; dismiss()
        } } }
    }
}

private struct HistoricalMovementPicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let receive: (Exercise) -> Void
    @State private var search = ""
    var body: some View {
        List(store.log.availableExercises.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { source in
            Button(source.name) { receive(source); dismiss() }
        }.searchable(text: $search).navigationTitle("Recorded Movement")
    }
}

private struct HistoricalSetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var workout: WorkoutEntry
    let exercise: Exercise
    let existing: WorkingSet?
    @State private var reps: String
    @State private var weight: String
    @State private var bodyweight: Bool
    @State private var warmup: Bool
    @State private var goodForm: Bool
    @State private var rir: Int
    @State private var recommendation: String
    @State private var failure: String?
    init(workout: Binding<WorkoutEntry>, exercise: Exercise, existing: WorkingSet? = nil) {
        _workout = workout; self.exercise = exercise; self.existing = existing
        _reps = State(initialValue: String(existing?.reps ?? exercise.recommendedReps ?? exercise.low))
        _weight = State(initialValue: existing?.weight.map { String($0) } ?? "")
        _bodyweight = State(initialValue: existing?.weight == nil)
        _warmup = State(initialValue: existing?.isWarmup ?? false)
        _goodForm = State(initialValue: existing?.goodForm ?? true)
        _rir = State(initialValue: existing?.rir ?? -1)
        _recommendation = State(initialValue: existing?.recommendedReps.map { String($0) } ?? "")
    }
    var body: some View {
        Form {
            TextField("Reps", text: $reps).keyboardType(.numberPad)
            Toggle("Bodyweight / No External Load", isOn: $bodyweight)
            if !bodyweight { TextField("Weight (kg)", text: $weight).keyboardType(.decimalPad) }
            Toggle("Warm-up Set", isOn: $warmup)
            Toggle("Good Form", isOn: $goodForm)
            TextField("Recommended Reps (optional)", text: $recommendation).keyboardType(.numberPad)
            if let target = Int(recommendation), let actual = Int(reps) {
                Text("Estimated RIR: \(min(3, max(0, target - actual)))").foregroundStyle(.secondary)
            } else {
            Picker("Reps in Reserve", selection: $rir) {
                Text("Not Recorded").tag(-1)
                ForEach(0...3, id: \.self) { Text($0 == 3 ? "3+" : String($0)).tag($0) }
            }
            }
            if let failure { Text(failure).foregroundStyle(.red) }
            if let existing {
                Button("Delete Set", role: .destructive) {
                    do { try workout.deleteSet(existing.id, exerciseID: exercise.id); dismiss() } catch { failure = error.localizedDescription }
                }
            }
        }
        .navigationTitle(existing == nil ? "Add Set" : "Edit Set")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Apply Set") {
            guard let count = Int(reps), (0...999).contains(count), bodyweight || BodyMetricKind.weight.parse(weight, permitted: 0...10000) != nil else {
                failure = "Enter 0–999 reps and a valid weight up to 10,000 kg."; return
            }
            let target = recommendation.isEmpty ? nil : Int(recommendation)
            guard recommendation.isEmpty || target.map({ (1...999).contains($0) }) == true else { failure = "Enter recommended reps from 1 to 999, or leave it blank."; return }
            var set = WorkingSet(reps: count, weight: bodyweight ? nil : BodyMetricKind.weight.parse(weight, permitted: 0...10000),
                                 rir: target.map { min(3, max(0, $0 - count)) } ?? (rir < 0 ? nil : rir), isWarmup: warmup, goodForm: goodForm, id: existing?.id ?? UUID())
            set.recommendedReps = target
            do { try workout.replaceSet(set, exerciseID: exercise.id, replacing: existing?.id); dismiss() } catch { failure = error.localizedDescription }
        } } }
    }
}
#endif
