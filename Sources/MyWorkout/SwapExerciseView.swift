#if os(iOS)
import WorkoutCore
import SwiftUI

struct SwapExerciseView: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise
    let store: WorkoutStore
    let finish: () -> Void
    @State private var search = ""
    @State private var option: Exercise?
    @State private var permanent = false

    private var options: [Exercise] {
        var seen: Set<String> = [Exercise.key(exercise.name)]
        return store.log.availableExercises
            .filter { seen.insert(Exercise.key($0.name)).inserted }
            .filter { search.isEmpty ? !$0.muscles.allSatisfy { !exercise.muscles.contains($0) }
                : $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        Page {
            SheetHeader(title: "Swap exercise", closeTitle: "Cancel")
            Text("Replace \(exercise.name). Linked lift history will still be visible.")
                .font(.subheadline).foregroundStyle(Palette.muted)
            TextField("Search or enter a lift name", text: $search)
                .textFieldStyle(.roundedBorder)
            Toggle("Keep this swap for future sessions", isOn: $permanent)
                .font(.subheadline)
            ForEach(options.prefix(30)) { lift in
                Button {
                    option = lift
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(lift.name)
                            ExerciseMuscles(exercise: lift)
                        }
                        Spacer()
                        if option?.id == lift.id { Image(systemName: "checkmark.circle.fill") }
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            let name = search.trimmingCharacters(in: .whitespacesAndNewlines)
            if !Exercise.key(name).isEmpty && Exercise.key(name) != Exercise.key(exercise.name)
                && !options.contains(where: { Exercise.key($0.name) == Exercise.key(name) }) {
                Button("Use “\(name)”") {
                    var custom = exercise
                    custom.name = name
                    option = custom
                }
                .buttonStyle(.bordered)
            }
            if let option {
                Button("Swap to \(option.name)") {
                    store.update { $0.swap(exercise.id, with: option, permanently: permanent) }
                    finish()
                    dismiss()
                }
                .buttonStyle(PrimaryButton())
            }
        }
    }
}
#endif
