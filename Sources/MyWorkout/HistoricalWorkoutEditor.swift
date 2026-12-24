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
    @State private var checkingFields = false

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
                if let failure { WorkoutIssue(message: failure) }
                Button("Delete Workout Log", role: .destructive) { deleting = true }
            }
        }
        .workoutFormSurface()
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
                WorkoutTextField(title: "Workout Name", text: $draft.session.name,
                    issue: checkingFields && draft.session.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Enter a workout name." : nil)
                DatePicker("Started", selection: $draft.started, in: ...Date.now)
                DatePicker("Finished", selection: Binding(get: { draft.completed ?? draft.started }, set: { draft.completed = $0 }), in: ...Date.now)
                if checkingFields, let completed = draft.completed, completed < draft.started {
                    WorkoutIssue(message: "Choose a finish time after the start time.")
                }
                Toggle("Deload", isOn: $draft.isDeload)
                WorkoutTextField(title: "Notes (Optional)", text: Binding(get: { draft.note ?? "" }, set: { draft.note = $0.isEmpty ? nil : $0 }), multiline: true)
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
        checkingFields = true
        failure = nil
        guard !draft.session.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.completed.map({ $0 >= draft.started }) ?? true else {
            WorkoutAccessibility.announce("Check the workout name and times.")
            return
        }
        do {
            var log = store.log
            try log.saveHistoricalWorkout(draft, expectedRevision: revision)
            if store.commit(log, reportFailure: false) { WorkoutAccessibility.announce("Workout log updated"); dismiss() }
            else { failure = "The workout couldn’t be saved. Your changes are still here." }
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
        }
        .workoutFormSurface()
        .searchable(text: $search).navigationTitle("Add Exercise")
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
                WorkoutTextField(title: "Display Name", text: $exercise.name, validate: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter an exercise name." : nil })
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
                WorkoutTextField(title: "Exercise Notes (Optional)", text: Binding(get: { exercise.note ?? "" }, set: { exercise.note = $0.isEmpty ? nil : $0 }), multiline: true, issue: (exercise.note?.count ?? 0) > 2_000 ? "Keep notes within 2,000 characters." : nil)
                Text("These details belong to this recorded workout.").font(.footnote).foregroundStyle(.secondary)
            }
            if let failure { WorkoutIssue(message: failure) }
            Button("Remove Exercise and Its Sets", role: .destructive) {
                do { try workout.deleteExercise(exercise.id); dismiss() } catch { failure = error.localizedDescription }
            }
        }
        .workoutFormSurface()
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
        }
        .workoutFormSurface()
        .searchable(text: $search).navigationTitle("Recorded Movement")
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
    @State private var reserve: Int?
    @State private var recommendation: String
    @State private var failure: String?
    @State private var checked: Set<Field> = []
    private enum Field { case reps, weight, recommendation }
    @FocusState private var focused: Field?
    init(workout: Binding<WorkoutEntry>, exercise: Exercise, existing: WorkingSet? = nil) {
        _workout = workout; self.exercise = exercise; self.existing = existing
        _reps = State(initialValue: String(existing?.reps ?? exercise.recommendedReps ?? exercise.low))
        _weight = State(initialValue: existing?.weight.map { String($0) } ?? "")
        _bodyweight = State(initialValue: existing?.weight == nil)
        _warmup = State(initialValue: existing?.isWarmup ?? false)
        _goodForm = State(initialValue: existing?.goodForm ?? true)
        _reserve = State(initialValue: existing?.reportedRIR)
        _recommendation = State(initialValue: existing?.recommendedReps.map { String($0) } ?? "")
    }
    var body: some View {
        Form {
            input("Reps", field: .reps, text: $reps)
            Toggle("Bodyweight / No External Load", isOn: $bodyweight)
            if !bodyweight { input("Weight", field: .weight, text: $weight, unit: "kg") }
            Toggle("Warm-up Set", isOn: $warmup)
            if !warmup {
                Toggle("Good form", isOn: $goodForm)
                ReservePicker(reserve: $reserve)
                if reserve == nil {
                    input("Recommended reps (optional)", field: .recommendation, text: $recommendation)
                }
            }
            if let failure { WorkoutIssue(message: failure) }
            if let existing {
                Button("Delete Set", role: .destructive) {
                    do { try workout.deleteSet(existing.id, exerciseID: exercise.id); dismiss() } catch { failure = error.localizedDescription }
                }
            }
        }
        .workoutFormSurface()
        .navigationTitle(existing == nil ? "Add Set" : "Edit Set")
        .onChange(of: focused) { old, _ in if let old { checked.insert(old) } }
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Apply Set") {
            let fields: [Field] = warmup || reserve != nil ? [.reps, .weight] : [.reps, .weight, .recommendation]
            checked.formUnion(fields)
            if let first = fields.first(where: { issue($0) != nil }) {
                focused = first
                WorkoutAccessibility.announce(issue(first) ?? "Check your set.")
                return
            }
            guard let count = Int(reps) else { return }
            let target = Int(recommendation)
            var set = WorkingSet(reps: count, weight: bodyweight ? nil : BodyMetricKind.weight.parse(weight, permitted: 0...10000),
                                 rir: warmup ? nil : reserve ?? min(3, max(0, (target ?? exercise.repRecommendation) - count)), isWarmup: warmup, goodForm: goodForm, id: existing?.id ?? UUID())
            set.recommendedReps = warmup || reserve != nil ? nil : (target ?? exercise.repRecommendation)
            do { try workout.replaceSet(set, exerciseID: exercise.id, replacing: existing?.id); dismiss() } catch { failure = error.localizedDescription }
        } } }
    }

    private func input(_ title: String, field: Field, text: Binding<String>, unit: String? = nil) -> some View {
        WorkoutField(title: title, unit: unit, issue: checked.contains(field) ? issue(field) : nil, focused: focused == field, activate: { focused = field }) {
            TextField(title, text: text).textFieldStyle(.plain)
                .keyboardType(field == .weight ? .decimalPad : .numberPad)
                .focused($focused, equals: field)
        }
    }

    private func issue(_ field: Field) -> String? {
        switch field {
        case .reps:
            Int(reps).map { (0...999).contains($0) } == true ? nil : "Enter 0–999 reps."
        case .weight:
            bodyweight || BodyMetricKind.weight.parse(weight, permitted: 0...10_000) != nil ? nil : "Enter 0–10,000 kg."
        case .recommendation:
            recommendation.isEmpty || Int(recommendation).map { (1...999).contains($0) } == true
                ? nil : "Enter 1–999 reps, or leave this blank."
        }
    }
}
#endif
