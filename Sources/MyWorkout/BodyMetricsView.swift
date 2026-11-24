#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

struct MeasureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: BodyMetricKind?
    let store: WorkoutStore
    var onSave: () -> Void = {}
    @State private var date = Date.now
    @State private var values: [BodyMetricKind: String] = [:]
    @State private var validation: [BodyMetricKind: String] = [:]
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                }
                Section {
                    ForEach(BodyMetricKind.allCases, id: \.self) { kind in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(kind.rawValue)
                                Spacer()
                                TextField("—", text: binding(for: kind))
                                    .multilineTextAlignment(.trailing)
                                    .font(.body.monospacedDigit())
                                    .keyboardType(.decimalPad)
                                    .focused($focus, equals: kind)
                                    .accessibilityLabel("\(kind.rawValue) in \(kind.unit)")
                                Text(kind.unit).foregroundStyle(Palette.muted)
                            }
                            if let message = validation[kind] {
                                Text(message).font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                } header: {
                    Text("Measurements")
                } footer: {
                    Text("Fill in any measurement. Saving again for the same date updates that reading.")
                }
                if let saveError { Text(saveError).font(.footnote).foregroundStyle(.red) }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Log measurements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).fontWeight(.semibold)
                        .disabled(!values.values.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func binding(for kind: BodyMetricKind) -> Binding<String> {
        Binding(get: { values[kind, default: ""] }, set: {
            values[kind] = $0
            validation[kind] = nil
            saveError = nil
        })
    }

    private func save() {
        var readings: [BodyMetricKind: Double] = [:]
        validation = [:]
        for kind in BodyMetricKind.allCases {
            let input = values[kind, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !input.isEmpty else { continue }
            if let value = kind.parse(input) {
                readings[kind] = value
            } else {
                validation[kind] = "Enter a value from \(kind.range.lowerBound.formatted()) to \(kind.range.upperBound.formatted()) \(kind.unit)."
            }
        }
        guard validation.isEmpty, !readings.isEmpty else {
            focus = BodyMetricKind.allCases.first { validation[$0] != nil }
            return
        }
        focus = nil
        if store.update({ $0.saveMeasurements(readings, on: date) }) {
            onSave()
            dismiss()
        } else {
            saveError = store.error ?? "Couldn’t save. Your entries are still here."
            store.error = nil
        }
    }
}

struct BodyMetricsView: View {
    let store: WorkoutStore
    @State private var metricKind = BodyMetricKind.weight
    @State private var showMeasurements = false
    @State private var metricToDelete: BodyMetric?
    @State private var saved = false

    var body: some View {
        let metrics = store.log.metrics.filter { !$0.record.isDeleted && $0.kind == metricKind }.sorted { $0.date < $1.date }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Body metrics").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button("Add", systemImage: "plus") { showMeasurements = true }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Log measurements")
            }
            Picker("Measurement", selection: $metricKind) {
                ForEach(BodyMetricKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)

            if saved {
                Label("Measurements saved", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(Palette.accent)
            }
            if let latest = metrics.last {
                valueText(latest).font(Palette.title(.title)).monospacedDigit()
                    .accessibilityLabel("Latest \(metricKind.rawValue.lowercased()): \(latest.value.formatted()) \(metricKind.unit)")
                if metrics.count >= 2 {
                    Chart(metrics.suffix(30)) { metric in
                        LineMark(x: .value("Date", metric.date), y: .value(metricKind.rawValue, metric.value))
                            .foregroundStyle(Palette.accent)
                        PointMark(x: .value("Date", metric.date), y: .value(metricKind.rawValue, metric.value))
                            .foregroundStyle(Palette.accent)
                    }
                    .chartYScale(domain: chartDomain(metrics))
                    .accessibilityChartDescriptor(WorkoutChartDescriptor(title: metricKind.rawValue, summary: "Recent body measurement readings.", unit: metricKind.unit,
                        points: metrics.suffix(30).map { .init(label: $0.date.formatted(date: .abbreviated, time: .omitted), value: $0.value) }))
                    .accessibilityLabel("\(metricKind.rawValue) trend across \(metrics.count) readings.")
                    .frame(height: 138)
                }
                if let baseline = metrics.last(where: {
                    $0.date <= Calendar.current.date(byAdding: .day, value: -7, to: latest.date) ?? latest.date
                }) {
                    let change = latest.value - baseline.value
                    Text("7-day change: \(change.formatted(.number.sign(strategy: .always()))) \(metricKind.unit)")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                ForEach(metrics.suffix(5).reversed()) { metric in
                    HStack {
                        Text(metric.date.formatted(date: .abbreviated, time: .omitted))
                        Spacer(minLength: 4)
                        valueText(metric)
                        Button("Remove measurement", systemImage: "ellipsis") { metricToDelete = metric }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .font(.subheadline)
                }
            } else {
                Text("Log \(metricKind.rawValue.lowercased()) to start seeing your trend.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .sheet(isPresented: $showMeasurements) { MeasureSheet(store: store) { saved = true } }
        .sensoryFeedback(.success, trigger: saved)
        .confirmationDialog("Remove this measurement?", isPresented: Binding(
            get: { metricToDelete != nil }, set: { if !$0 { metricToDelete = nil } }
        )) {
            Button("Remove measurement", role: .destructive) {
                if let id = metricToDelete?.id { store.update { $0.removeMetric(id) } }
                metricToDelete = nil
            }
        }
    }

    private func chartDomain(_ metrics: [BodyMetric]) -> ClosedRange<Double> {
        let values = metrics.suffix(30).map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let margin = max((high - low) * 0.05, abs(high) * 0.005, 0.1)
        return (low - margin)...(high + margin)
    }

    private func valueText(_ metric: BodyMetric) -> Text {
        Text("\(metric.value.formatted(.number.precision(.fractionLength(0...2)))) \(metric.kind.unit)")
            .monospacedDigit()
    }
}
#endif
