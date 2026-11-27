#if os(iOS)
import SwiftUI
import WorkoutCore

struct WorkoutDefaultsForm: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let includesRecovery: Bool
    let save: (WorkoutSetDefaults, WorkoutRecoveryDefaults?) throws -> Void

    @State private var weight: String
    @State private var reps: String
    @State private var values: WorkoutSetDefaults
    @State private var recovery: WorkoutRecoveryDefaults
    @State private var failure: String?

    init(title: String, values: WorkoutSetDefaults?, recovery: WorkoutRecoveryDefaults? = nil,
         includesRecovery: Bool = false, save: @escaping (WorkoutSetDefaults, WorkoutRecoveryDefaults?) throws -> Void) {
        self.title = title
        self.includesRecovery = includesRecovery
        self.save = save
        _weight = State(initialValue: values?.weightKg.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...6))) } ?? "")
        _reps = State(initialValue: values?.reps.map(String.init) ?? "")
        _values = State(initialValue: values ?? WorkoutSetDefaults())
        _recovery = State(initialValue: recovery ?? WorkoutRecoveryDefaults())
    }

    var body: some View {
        Form {
            Section {
                TextField("Weight (kg)", text: $weight).keyboardType(.decimalPad)
                TextField("Reps", text: $reps).keyboardType(.numberPad)
                flag("Set type", value: $values.warmup, yes: "Warm-up", no: "Working set")
                flag("Form", value: $values.goodForm, yes: "Good form", no: "Flagged form")
            } header: {
                Text(title)
            } footer: {
                Text(includesRecovery ? "These values fill the first set. Leave fields blank to enter them as you go."
                    : "Exercise defaults override the workout defaults. Blank fields use the workout’s defaults when available.")
            }
            if includesRecovery {
                Section("Recovery check-in") {
                    choice("Energy", value: $recovery.energy, range: 1...5)
                    choice("Soreness", value: $recovery.soreness, range: 1...5)
                }
            }
            if let failure { Text(failure).foregroundStyle(Palette.danger) }
        }
        .workoutFormSurface()
        .navigationTitle("Logging defaults")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save defaults", action: saveDefaults) }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func choice(_ title: String, value: Binding<Int?>, range: ClosedRange<Int>) -> some View {
        Picker(title, selection: value) {
            Text(includesRecovery ? "None" : "Inherit").tag(Int?.none)
            ForEach(range, id: \.self) { Text($0 == 3 && range.lowerBound == 0 ? "3+" : String($0)).tag(Optional($0)) }
        }
    }

    private func flag(_ title: String, value: Binding<Bool?>, yes: String, no: String) -> some View {
        Picker(title, selection: value) {
            Text(includesRecovery ? "None" : "Inherit").tag(Bool?.none)
            Text(yes).tag(Optional(true))
            Text(no).tag(Optional(false))
        }
    }

    private func saveDefaults() {
        var updated = values
        updated.rir = nil
        let weightText = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        let repsText = reps.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.weightKg = BodyMetricKind.weight.parse(weightText, permitted: 0...10_000)
        updated.reps = Int(repsText)
        guard (weightText.isEmpty || updated.weightKg != nil), (repsText.isEmpty || updated.reps != nil), updated.isValid else {
            failure = "Use a weight from 0 to 10,000 kg and 1 to 999 reps, or leave the field blank."
            return
        }
        do { try save(updated, includesRecovery ? recovery : nil); dismiss() }
        catch { failure = error.localizedDescription }
    }
}
#endif
