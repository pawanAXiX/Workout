#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

struct MeasureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: BodyMetricKind?
    let store: WorkoutStore
    var prefill: CoachAction?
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
                        measurementInput(kind)
                    }
                } header: {
                    Text("Measurements")
                } footer: {
                    Text("Fill in any measurement. Saving again for the same date updates that reading.")
                }
                if let saveError { WorkoutIssue(message: saveError) }
            }
            .scrollDismissesKeyboard(.interactively)
            .workoutFormSurface()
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
        .onAppear {
            guard let prefill else { return }
            date = prefill.day.flatMap { DayKey.date(from: $0) } ?? date
            values[.weight] = prefill.weightKg.map { $0.formatted(.number.grouping(.never)) }
            values[.height] = prefill.heightCm.map { $0.formatted(.number.grouping(.never)) }
            values[.waist] = prefill.waistCm.map { $0.formatted(.number.grouping(.never)) }
            values[.bodyFat] = prefill.bodyFatPercent.map { $0.formatted(.number.grouping(.never)) }
        }
    }

    private func measurementInput(_ kind:BodyMetricKind) -> some View {
        WorkoutField(title: kind.rawValue, unit: kind.unit, issue: validation[kind], focused: focus == kind, activate: { focus = kind }) {
            TextField(kind.rawValue, text: binding(for: kind), prompt: Text("Optional"))
                .textFieldStyle(.plain)
                .monospacedDigit()
                .keyboardType(.decimalPad)
                .focused($focus, equals: kind)
        }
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
            if let focus, let error = validation[focus] { WorkoutAccessibility.announce(error) }
            return
        }
        focus = nil
        if store.update({ $0.saveMeasurements(readings, on: date) }) {
            onSave()
            WorkoutAccessibility.announce("Measurements saved")
            dismiss()
        } else {
            saveError = store.error ?? "Couldn’t save. Your entries are still here."
            store.error = nil
        }
    }
}

struct BodyMetricsView: View {
    let store: WorkoutStore
    @State private var metricKind: BodyMetricKind
    @State private var showMeasurements = false
    @State private var metricToDelete: BodyMetric?
    @State private var editingMetric: BodyMetric?
    @State private var saved = false

    init(store: WorkoutStore, metric: BodyMetricKind = .weight) {
        self.store = store
        _metricKind = State(initialValue: metric)
    }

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
            CoachAssist(store:store,title:"Review body trends",prompt:"Review my logged weight, height, waist and body-fat readings and trends. Explain measurement variability and what the available data supports. Avoid diagnosing health conditions or inferring changes from a single reading.")
            Picker("Measurement", selection: $metricKind) {
                ForEach(BodyMetricKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.workoutAdaptivePicker()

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
                if metricKind == .weight {
                    let trend = WeightReview(metrics)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("7-day average").font(.headline)
                        if let mean = trend.average {
                            Text("\(mean.formatted(.number.precision(.fractionLength(1)))) kg · \(trend.days) days logged")
                                .monospacedDigit()
                            if let change = trend.changePercent {
                                Text("\(change.formatted(.number.sign(strategy: .always()).precision(.fractionLength(2))))% from the previous 7 days")
                                if trend.twoWeeksFlat {
                                    Text("No increase for two weeks. If gaining is your goal, review your food log and recovery.")
                                }
                            } else {
                                Text("Log weight on three days in each week to compare averages.")
                            }
                        } else {
                            Text("Log weight on at least three days this week to see an average.")
                        }
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                } else if let baseline = metrics.last(where: {
                    $0.date <= Calendar.current.date(byAdding: .day, value: -7, to: latest.date) ?? latest.date
                }) {
                    let change = latest.value - baseline.value
                    Text("Change since \(baseline.date.formatted(date: .abbreviated, time: .omitted)): \(change.formatted(.number.sign(strategy: .always()))) \(metricKind.unit)")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                ForEach(metrics.reversed()) { metric in
                    HStack {
                        Text(metric.date.formatted(date: .abbreviated, time: .omitted))
                        Spacer(minLength: 4)
                        valueText(metric)
                        Menu {
                            Button("Edit Measurement", systemImage: "pencil") { editingMetric = metric }
                            Button("Delete Measurement", systemImage: "trash", role: .destructive) { metricToDelete = metric }
                        } label: { Label("Measurement Options", systemImage: "ellipsis").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44) }

                    }
                    .font(.subheadline)
                }
            } else {
                Text("Log \(metricKind.rawValue.lowercased()) to start seeing your trend.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .sheet(isPresented: $showMeasurements) { MeasureSheet(store: store) { saved = true } }
        .sheet(item: $editingMetric) { metric in NavigationStack { MeasurementEditor(store: store, measurement: metric) } }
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
