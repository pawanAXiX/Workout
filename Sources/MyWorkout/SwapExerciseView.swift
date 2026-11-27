#if os(iOS)
import WorkoutCore
import SwiftUI

struct SwapExerciseView: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise
    let store: WorkoutStore
    let finish: () -> Void
    let embedded: Bool
    @State private var search = ""
    @State private var option: Exercise?
    @State private var permanent = false
    @State private var useEquipment = true

    init(exercise: Exercise, store: WorkoutStore, prefill: CoachAction? = nil, embedded: Bool = false, finish: @escaping () -> Void) {
        self.exercise = exercise
        self.store = store
        self.finish = finish
        self.embedded = embedded
        _search = State(initialValue: prefill?.replacement ?? "")
        _permanent = State(initialValue: prefill?.permanent ?? false)
        _option = State(initialValue: try? prefill?.swapReplacement(for: exercise, in: store.log))
    }

    private var options: [Exercise] {
        ExerciseEquipment.alternatives(for: exercise, in: store.log.availableExercises,
            profile: useEquipment ? store.log.selectedEquipmentProfile : nil, search: search)
            .filter { store.log.canSwap(exercise.id, with: $0) }
    }

    var body: some View {
        if embedded { content }
        else { NavigationStack { content } }
    }

    private var content: some View {
            List {
                Section {
                    Text("Replace \(exercise.name)").font(.headline)
                    Toggle("Keep for future workouts", isOn: $permanent)
                    if let profile = store.log.selectedEquipmentProfile {
                        Toggle("Available at \(profile.name)", isOn: $useEquipment)
                    }
                } footer: {
                    Text("Choose a similar muscle focus, then check the setup and load. Session-only swaps keep your original program.")
                }
                Section(search.isEmpty ? "Similar muscle focus" : "Search results") {
                    ForEach(options) { lift in
                        Button { option = lift } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(lift.name).font(.headline).foregroundStyle(Palette.ink)
                                    ExerciseMuscles(exercise: lift)
                                    if let kit = ExerciseEquipment.required(for: lift) {
                                        Text(kit.rawValue).font(.caption).foregroundStyle(Palette.muted)
                                    }
                                }
                                Spacer(minLength: 8)
                                if option?.exerciseID == lift.exerciseID { Image(systemName: "checkmark.circle.fill") }
                            }.frame(minHeight: 44)
                        }.accessibilityAddTraits(option?.exerciseID == lift.exerciseID ? .isSelected : [])
                    }
                    if options.isEmpty {
                        Text("No matching exercises. Try a different search or turn off the equipment filter.")
                            .font(.subheadline).foregroundStyle(Palette.muted)
                    }
                }
                let name = search.trimmingCharacters(in: .whitespacesAndNewlines)
                if !Exercise.key(name).isEmpty && Exercise.key(name) != Exercise.key(exercise.name)
                    && store.log.definition(matching: name) == nil
                    && !store.log.availableExercises.contains(where: { $0.slug == Exercise.slug(name) }) {
                    Section {
                        Button("Use custom exercise “\(name)”") {
                            var custom = exercise
                            custom.name = name
                            custom.definitionID = nil
                            option = custom
                        }
                        Text("Custom exercises inherit the current prescription and muscles. Check their equipment yourself.")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }
                }
            }
            .workoutFormSurface()
            .searchable(text: $search, prompt: "Search exercises")
            .navigationTitle("Swap exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                if let option {
                    Button("Swap to \(option.name)") {
                        var draft = store.log
                        guard draft.swap(exercise.id, with: option, permanently: permanent), store.commit(draft) else { return }
                        finish()
                        dismiss()
                    }
                    .buttonStyle(PrimaryButton())
                    .disabled(!store.log.canSwap(exercise.id, with: option))
                    .padding(16).background(Palette.surface)
                }
            }
    }
}
#endif
