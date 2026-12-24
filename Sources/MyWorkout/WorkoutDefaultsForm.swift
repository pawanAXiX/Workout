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
    @State private var checked: Set<Input> = []
    @FocusState private var focused: Input?
    private enum Input { case weight, reps }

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
                WorkoutField(title: "Weight (Optional)", unit: "kg", issue: checked.contains(.weight) ? weightIssue : nil, focused: focused == .weight, activate: { focused = .weight }) {
                    TextField("Weight", text: $weight).textFieldStyle(.plain)
                        .keyboardType(.decimalPad).focused($focused, equals: .weight)
                }
                WorkoutField(title: "Reps (Optional)", issue: checked.contains(.reps) ? repsIssue : nil, focused: focused == .reps, activate: { focused = .reps }) {
                    TextField("Reps", text: $reps).textFieldStyle(.plain)
                        .keyboardType(.numberPad).focused($focused, equals: .reps)
                }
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
            if let failure { WorkoutIssue(message: failure) }
        }
        .workoutFormSurface()
        .onChange(of: focused) { old, _ in if let old { checked.insert(old) } }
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

    private var weightIssue: String? {
        let value = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || BodyMetricKind.weight.parse(value, permitted: 0...10_000) != nil
            ? nil : "Enter 0–10,000 kg, or leave this blank."
    }

    private var repsIssue: String? {
        let value = reps.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || Int(value).map { (1...999).contains($0) } == true
            ? nil : "Enter 1–999 reps, or leave this blank."
    }

    private func saveDefaults() {
        checked.formUnion([.weight, .reps])
        failure = nil
        if let issue = weightIssue ?? repsIssue {
            focused = weightIssue != nil ? .weight : .reps
            WorkoutAccessibility.announce(issue)
            return
        }
        var updated = values
        updated.rir = nil
        let weightText = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        let repsText = reps.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.weightKg = BodyMetricKind.weight.parse(weightText, permitted: 0...10_000)
        updated.reps = Int(repsText)
        do { try save(updated, includesRecovery ? recovery : nil); dismiss() }
        catch { failure = error.localizedDescription }
    }
}
#endif
