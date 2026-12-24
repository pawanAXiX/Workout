#if os(iOS)
import SwiftUI
import WorkoutCore

struct ExerciseMuscles: View {
    let exercise: Exercise
    var store: WorkoutStore?
    var sessionID: UUID?
    @State private var edit = false

    var body: some View {
        Group {
            if let caption = ExerciseCatalog.muscleCaption(for: exercise) {
                Text(caption)
                    .font(.footnote).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal:false,vertical:true)
                    .accessibilityLabel(ExerciseCatalog.muscleAccessibility(for: exercise))
            } else if store != nil {
                Button("Set muscles") { edit = true }
                    .font(.footnote)
                    .accessibilityLabel("Set muscles for \(exercise.name)")
            }
        }
        .sheet(isPresented: $edit) {
            if let store { MusclePicker(exercise: exercise, store: store, sessionID: sessionID) }
        }
    }
}

struct MusclePicker: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise
    let store: WorkoutStore
    let sessionID: UUID?
    @State private var chosen: Set<Muscle>

    init(exercise: Exercise, store: WorkoutStore, sessionID: UUID?, initialMuscles: [Muscle]? = nil) {
        self.exercise = exercise
        self.store = store
        self.sessionID = sessionID
        _chosen = State(initialValue: Set(initialMuscles ?? ExerciseCatalog.muscles(for: exercise)))
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(Muscle.allCases) { muscle in
                    Toggle(muscle.rawValue, isOn: Binding(
                        get: { chosen.contains(muscle) },
                        set: { if $0 { chosen.insert(muscle) } else { chosen.remove(muscle) } }
                    ))
                }
            }
            .workoutFormSurface()
            .navigationTitle("Muscles trained")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.update({ $0.setMuscles(Muscle.allCases.filter { chosen.contains($0) },
                                                       exerciseID: exercise.id, sessionID: sessionID, definitionID: exercise.exerciseID) }) {
                            dismiss()
                        }
                    }.disabled(chosen.isEmpty)
                }
            }
        }
    }
}
#endif
