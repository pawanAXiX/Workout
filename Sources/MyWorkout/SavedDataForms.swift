#if os(iOS)
import SwiftUI
import WorkoutCore

struct NutrientEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let nutrient: NutrientDefinition
    @State private var name: String
    @State private var unit: String
    @State private var failure: String?
    @State private var deleting = false
    init(store: WorkoutStore, nutrient: NutrientDefinition) {
        self.store = store; self.nutrient = nutrient
        _name = State(initialValue: nutrient.name); _unit = State(initialValue: nutrient.unit)
    }
    var body: some View {
        Form {
            TextField("Name", text: $name)
            Picker("Unit", selection: $unit) { ForEach(["g", "mg", "mcg"], id: \.self) { Text($0) } }
            Text("Changing units converts all saved amounts. Deleting this nutrient removes its amounts from every food entry and future photo estimates.").font(.footnote).foregroundStyle(.secondary)
            Button("Save Changes") { change(deleting: false) }
            Button("Delete Nutrient", role: .destructive) { deleting = true }
            if let failure { Text(failure).foregroundStyle(.red) }
        }.navigationTitle("Edit Nutrient")
        .confirmationDialog("Delete \(nutrient.name) and all its saved amounts?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Nutrient", role: .destructive) { change(deleting: true) }
        }
    }
    private func change(deleting: Bool) {
        do {
            guard store.log.nutrientDefinitions?.first(where: { $0.id == nutrient.id }) == nutrient else {
                failure = "This nutrient changed. Reopen it before editing."; return
            }
            var log = store.log
            if deleting { try log.deleteNutrient(nutrient.id) } else { try log.editNutrient(nutrient.id, name: name, unit: unit) }
            if store.commit(log) { dismiss() } else { failure = store.error }
        } catch { failure = error.localizedDescription }
    }
}

struct MeasurementEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let measurement: BodyMetric
    @State private var value: String
    @State private var kind: BodyMetricKind
    @State private var date: Date
    @State private var failure: String?
    init(store: WorkoutStore, measurement: BodyMetric) {
        self.store = store; self.measurement = measurement
        _value = State(initialValue: String(measurement.value)); _kind = State(initialValue: measurement.kind); _date = State(initialValue: measurement.date)
    }
    var body: some View {
        Form {
            Picker("Measurement", selection: $kind) { ForEach(BodyMetricKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            TextField("Value (\(kind.unit))", text: $value).keyboardType(.decimalPad)
            DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
            if let failure { Text(failure).foregroundStyle(.red) }
        }.navigationTitle("Edit Measurement")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") {
                do {
                    guard let current = store.log.metrics.first(where: { $0.id == measurement.id && !$0.record.isDeleted }), current.record.updatedAt == measurement.record.updatedAt else { throw FileFormatError.message("This measurement changed. Reopen it before editing.") }
                    guard let amount = kind.parse(value) else { throw FileFormatError.message("Enter a valid value for \(kind.rawValue).") }
                    var log = store.log; try log.editMeasurement(measurement.id, value: amount, kind: kind, date: date)
                    if store.commit(log) { dismiss() } else { failure = store.error }
                } catch { failure = error.localizedDescription }
            } }
        }
    }
}
#endif
