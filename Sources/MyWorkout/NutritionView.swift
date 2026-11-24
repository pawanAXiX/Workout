#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

struct CaloriesCard: View {
    let store: WorkoutStore
    @State private var showDay = false
    @State private var add = false

    var body: some View {
        let totals = store.log.nutrition(on: .now)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { showDay = true } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Calories").font(Palette.title(.title2))
                        Text("\(totals.kcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                            .font(.headline.monospacedDigit())
                    }
                }.buttonStyle(.plain).accessibilityLabel("Open today's calorie entries")
                Spacer()
                GlossaryInfo(id: "kcal")
                Button("Add", systemImage: "plus") { add = true }.buttonStyle(.bordered)
            }
            if totals.hasMacros {
                Text("Protein \(totals.protein.formatted()) g · Carbs \(totals.carbs.formatted()) g · Fat \(totals.fat.formatted()) g")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            if let target = store.log.dailyCalorieTarget {
                ProgressView(value: min(totals.kcal, Double(target)), total: Double(target))
                    .tint(Palette.accent)
                    .accessibilityLabel("\(totals.kcal.formatted()) of \(target) calories")
                Text("Daily target \(target) kcal").font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .chartPanel()
        .sheet(isPresented: $showDay) { NutritionDayView(store: store) }
        .sheet(isPresented: $add) { NutritionForm(store: store) }
    }
}

struct NutritionDayView: View {
    let store: WorkoutStore
    @State private var date = Date.now
    @State private var editing: NutritionEntry?
    @State private var add = false

    var body: some View {
        NavigationStack {
            List {
                DatePicker("Day", selection: $date, in: ...Date.now, displayedComponents: .date)
                let entries = (store.log.nutritionEntries ?? []).filter { $0.dayKey == DayKey.string(from: date) }
                    .sorted { $0.createdAt < $1.createdAt }
                if entries.isEmpty { Text("No calories logged for this day.").foregroundStyle(.secondary) }
                ForEach(entries) { entry in
                    Button { editing = entry } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(entry.label?.isEmpty == false ? entry.label! : "Food entry").font(.headline)
                                Spacer()
                                Text("\(entry.kcal.formatted()) kcal").monospacedDigit()
                            }
                            Text(entry.createdAt.formatted(date: .omitted, time: .shortened)).font(.caption)
                            if entry.mode == .macros {
                                Text("Protein \((entry.proteinG ?? 0).formatted()) g · Carbs \((entry.carbsG ?? 0).formatted()) g · Fat \((entry.fatG ?? 0).formatted()) g")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { store.update { $0.deleteNutrition(entry.id) } } }
                }
            }
            .navigationTitle("Calories")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DismissButton() }
                ToolbarItem(placement: .primaryAction) { Button("Add", systemImage: "plus") { add = true } }
            }
            .sheet(item: $editing) { NutritionForm(store: store, existing: $0) }
            .sheet(isPresented: $add) { NutritionForm(store: store, initialDate: date) }
        }
    }
}

struct NutritionForm: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    var existing: NutritionEntry?
    var initialDate = Date.now
    @State private var date = Date.now
    @State private var mode = NutritionMode.calories
    @State private var label = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var failure: String?

    private func amount(_ text: String, maximum: Double) -> Double? {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return 0 }
        return BodyMetricKind.weight.parse(text, permitted: 0...maximum)
    }

    private var computed: Double? {
        guard let p = amount(protein, maximum: 1000), let c = amount(carbs, maximum: 1000),
              let f = amount(fat, maximum: 1000) else { return nil }
        return 4 * p + 4 * c + 9 * f
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Entry type", selection: $mode) {
                    Text("Calories only").tag(NutritionMode.calories)
                    Text("Breakdown").tag(NutritionMode.macros)
                }.pickerStyle(.segmented)
                TextField("Label (optional)", text: $label)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                if mode == .calories {
                    number("Calories (kcal)", text: $kcal)
                } else {
                    number("Protein (g)", text: $protein)
                    number("Carbs (g)", text: $carbs)
                    number("Fat (g)", text: $fat)
                    Text("= \((computed ?? 0).formatted()) kcal").font(.headline.monospacedDigit())
                    GlossaryInfo(id: "macros")
                }
                if let failure { Text(failure).foregroundStyle(.red).font(.footnote) }
            }
            .navigationTitle(existing == nil ? "Add calories" : "Edit calories")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear {
                if let existing {
                    date = DayKey.date(from: existing.dayKey) ?? initialDate
                    mode = existing.mode
                    label = existing.label ?? ""
                    kcal = existing.kcal.formatted(.number.grouping(.never))
                    protein = (existing.proteinG ?? 0).formatted(.number.grouping(.never))
                    carbs = (existing.carbsG ?? 0).formatted(.number.grouping(.never))
                    fat = (existing.fatG ?? 0).formatted(.number.grouping(.never))
                } else { date = initialDate }
            }
        }
    }

    private func number(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).keyboardType(.decimalPad).accessibilityLabel(title)
    }

    private func save() {
        guard let direct = amount(kcal, maximum: 10_000), let p = amount(protein, maximum: 1000),
              let c = amount(carbs, maximum: 1000), let f = amount(fat, maximum: 1000) else {
            failure = "Enter valid amounts using numbers."; return
        }
        var entry = NutritionEntry(id: existing?.id ?? UUID(), date: date, label: label.isEmpty ? nil : label,
                                   mode: mode, directKcal: direct, protein: p, carbs: c, fat: f)
        if let existing { entry.createdAt = existing.createdAt }
        guard entry.isValid else { failure = "Enter a positive total up to 10,000 kcal, macros up to 1,000 g, and a label of 40 characters or fewer."; return }
        if store.update({ $0.saveNutrition(entry) }) { dismiss() }
        else { failure = store.error ?? "Couldn’t save. Your entries are still here."; store.error = nil }
    }
}

struct NutritionSettings: View {
    let store: WorkoutStore
    @State private var target = ""
    @State private var failure: String?

    var body: some View {
        Form {
            TextField("Daily calorie target", text: $target).keyboardType(.numberPad)
                .accessibilityLabel("Daily calorie target in kcal")
            if let failure { Text(failure).foregroundStyle(.red) }
            Button("Save target") {
                guard let amount = BodyMetricKind.weight.parse(target, permitted: 1...10000),
                      amount.rounded() == amount else { failure = "Enter a whole number from 1 to 10,000."; return }
                if store.update({ $0.dailyCalorieTarget = Int(amount) }) { failure = "Target saved." }
            }
            Button("Clear target") { if store.update({ $0.dailyCalorieTarget = nil }) { target = ""; failure = nil } }
        }
        .navigationTitle("Nutrition")
        .onAppear { target = store.log.dailyCalorieTarget.map(String.init) ?? "" }
    }
}

struct NutritionInsights: View {
    let store: WorkoutStore
    @State private var selectedDate: Date?

    var body: some View {
        let calendar = Calendar.current
        let days = (0..<20).compactMap { calendar.date(byAdding: .day, value: $0 - 19, to: calendar.startOfDay(for: .now)) }
        let series = InsightsCalculator.nutritionDaily(store.log.nutritionEntries ?? [], days: days)
        let visible = Array(series.suffix(14))
        VStack(alignment: .leading, spacing: 10) {
            Text("Nutrition").font(Palette.title(.title2))
            Text("Daily calories and a seven-day average.").font(.caption).foregroundStyle(Palette.muted)
            if (store.log.nutritionEntries ?? []).isEmpty {
                Text("No calories logged yet.").font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart {
                    ForEach(visible) { point in
                        if let day = DayKey.date(from: point.dayKey) {
                            BarMark(x: .value("Day", day, unit: .day), y: .value("kcal", point.kcal))
                                .foregroundStyle(Palette.lilac)
                            if let index = series.firstIndex(where: { $0.dayKey == point.dayKey }), index >= 6 {
                                let average = series[(index - 6)...index].reduce(0) { $0 + $1.kcal } / 7
                                LineMark(x: .value("Day", day), y: .value("Average", average)).foregroundStyle(Palette.accent)
                            }
                        }
                    }
                }
                .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Nutrition", summary: "Fourteen days of calorie totals.", unit: "kcal",
                    points: visible.map { .init(label: $0.dayKey, value: $0.kcal) }))
                .frame(height: 155).chartXSelection(value: $selectedDate)
                .accessibilityLabel("Daily calories for the last fourteen days with a seven-day average.")
                let selected = selectedDate.map { DayKey.string(from: $0) } ?? DayKey.string(from: .now)
                if let day = series.first(where: { $0.dayKey == selected }) {
                    Text("\(day.dayKey): \(day.kcal.formatted()) kcal").font(.subheadline.monospacedDigit())
                    if day.hasMacros {
                        Text("Protein \(day.protein.formatted()) g · Carbs \(day.carbs.formatted()) g · Fat \(day.fat.formatted()) g")
                            .font(.caption).foregroundStyle(Palette.muted)
                    } else { Text("No macro breakdown logged for this day.").font(.caption).foregroundStyle(Palette.muted) }
                }
            }
        }
    }
}

private struct DismissButton: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { Button("Done") { dismiss() } }
}
#endif
