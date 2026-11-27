#if os(iOS)
import SwiftUI
import WorkoutCore

struct SupersetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let exerciseID: String
    var initialAction: CoachAction? = nil
    var embedded = false
    @State private var partnerID = ""
    @State private var permanent = false
    @State private var initialized = false
    @State private var failure: String?
    var body: some View {
        if embedded { content }
        else { NavigationStack { content } }
    }
    private var content: some View {
            Form {
                if let entry = store.log.active, let exercise = entry.session.exercises.first(where: { $0.id == exerciseID }) {
                    Section {
                        Text(exercise.name).font(.headline)
                        Picker("Pair with", selection: $partnerID) {
                            Text("None — straight sets").tag("")
                            ForEach(entry.session.exercises.filter { $0.id != exerciseID && entry.visibleSets(for: $0).isEmpty }) { lift in
                                Text(lift.name).tag(lift.id)
                            }
                        }.pickerStyle(.menu)
                        Toggle("Keep for future workouts", isOn: $permanent)
                    } footer: {
                        Text("Alternate one working set of each exercise. Automatic rest starts after both movements in a round. Warm-ups keep their own rest. Only exercises with no logged sets can be regrouped.")
                    }
                    .onAppear {
                        if !initialized {
                            initialized = true
                            permanent = initialAction?.permanent ?? false
                            if initialAction?.enabled == false { partnerID = "" }
                            else if var selector = initialAction, let partner = selector.partner {
                                selector.exercise = partner
                                partnerID = (try? selector.supersetExercise(in: store.log).id) ?? ""
                            } else { partnerID = entry.supersetPartner(for: exercise)?.id ?? "" }
                        }
                    }
                }
                if let failure { Text(failure).foregroundStyle(Palette.danger) }
            }
            .workoutFormSurface()
            .navigationTitle("Superset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            var log = store.log
                            try log.setSuperset(exerciseID: exerciseID, partnerID: partnerID.isEmpty ? nil : partnerID, permanently: permanent)
                            if store.commit(log) { dismiss() }
                            else { failure = store.error }
                        } catch { failure = error.localizedDescription }
                    }
                }
            }
    }
}

struct SupersetExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    var body: some View {
        NavigationStack {
            List {
                if let entry = store.log.active {
                    ForEach(entry.session.exercises) { exercise in
                        NavigationLink { SupersetEditor(store: store, exerciseID: exercise.id, embedded: true) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(exercise.name)
                                if !entry.visibleSets(for: exercise).isEmpty { Text("Already logged").font(.caption).foregroundStyle(Palette.muted) }
                            }
                        }.disabled(!entry.visibleSets(for: exercise).isEmpty)
                    }
                }
            }.workoutFormSurface().navigationTitle("Choose superset exercise")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}
#endif
