#if os(iOS)
import SwiftUI
import WorkoutCore

struct ReservePicker: View {
    @Binding var reserve: Int?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text("Reps in reserve")
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Picker("Reps in reserve", selection: $reserve) {
                Text("Not rated").tag(Int?.none)
                Text("0 · No reps left").tag(Int?.some(0))
                Text("1 rep").tag(Int?.some(1))
                Text("2 reps").tag(Int?.some(2))
                Text("3+ reps").tag(Int?.some(3))
            }
            .labelsHidden().pickerStyle(.menu)
            .frame(minHeight: 44)
            .accessibilityLabel("Reps in reserve")
            .accessibilityHint("How many more reps could you have completed with good form?")
        }
    }
}

struct ActiveSetEdit: Identifiable {
    let workoutID: UUID
    let exercise: Exercise
    let set: WorkingSet
    var id: UUID { self.set.id }
}

struct ActiveSetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Field?
    private enum Field { case reps, weight }
    let store: WorkoutStore
    let target: ActiveSetEdit
    @State private var reps: String
    @State private var weight: String
    @State private var warmup: Bool
    @State private var goodForm: Bool
    @State private var reserve: Int?
    @State private var submitted = false
    @State private var failure: String?

    init(store: WorkoutStore, target: ActiveSetEdit) {
        self.store = store; self.target = target
        _reps = State(initialValue: String(target.set.reps))
        _weight = State(initialValue: target.set.weight?.formatted(.number.grouping(.never).precision(.fractionLength(0...6))) ?? "")
        _warmup = State(initialValue: target.set.isWarmup)
        _goodForm = State(initialValue: target.set.goodForm)
        _reserve = State(initialValue: target.set.reportedRIR)
    }

    private var input: WorkoutSetInput { .init(reps: reps, weight: weight) }

    var body: some View {
        NavigationStack {
            Form {
                Section(target.exercise.name) {
                    WorkoutField(title: "Reps", issue: submitted ? input.repsError : nil, focused: focused == .reps, activate: { focused = .reps }) {
                        TextField("Reps", text: $reps).textFieldStyle(.plain)
                            .keyboardType(.numberPad).focused($focused, equals: .reps)
                    }
                    WorkoutField(title: "Weight (Optional)", unit: "kg", issue: submitted ? input.weightError : nil, focused: focused == .weight, activate: { focused = .weight }) {
                        TextField("Weight", text: $weight).textFieldStyle(.plain)
                            .keyboardType(.decimalPad).focused($focused, equals: .weight)
                    }
                    Toggle("Warm-up set", isOn: $warmup)
                    if !warmup { Toggle("Good form", isOn: $goodForm) }
                }
                Section {
                    if !warmup { ReservePicker(reserve: $reserve) }
                    Text("Saving updates this set only. Other sets, the rest timer and your program stay as they are.")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                if let failure { WorkoutIssue(message: failure) }
            }
            .workoutFormSurface()
            .navigationTitle("Edit set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func save() {
        submitted = true
        guard input.isValid, let count = input.parsedReps else {
            focused = input.repsError != nil ? .reps : .weight
            WorkoutAccessibility.announce(input.repsError ?? input.weightError ?? "Check the set values")
            return
        }
        do {
            var log = store.log
            try log.editActiveSet(workoutID: target.workoutID, exerciseID: target.exercise.id, setID: target.set.id,
                                  expectedRevision: target.set.record.updatedAt, reps: count, weight: input.parsedWeight,
                                  warmup: warmup, goodForm: goodForm, reportedRIR: reserve)
            if store.commit(log) { WorkoutAccessibility.announce("Set updated"); dismiss() }
            else { failure = store.error; WorkoutAccessibility.announce(failure ?? "Couldn’t save the set") }
        } catch {
            failure = error.localizedDescription
            WorkoutAccessibility.announce(error.localizedDescription)
        }
    }
}
#endif
