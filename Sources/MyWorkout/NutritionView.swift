#if os(iOS)
import Charts
import SwiftUI
import WorkoutCore

struct CaloriesCard: View {
    let store: WorkoutStore
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showDay = false
    @State private var add = false

    var body: some View {
        let totals = store.log.nutrition(on: .now)
        VStack(alignment: .leading, spacing: 10) {
            (textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())) {
                Button { showDay = true } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Calories").font(Palette.title(.title2))
                        Text("\(totals.kcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                            .font(.headline.monospacedDigit())
                    }
                }.buttonStyle(.plain).accessibilityLabel("Open today's calorie entries")
                if !textSize.isAccessibilitySize { Spacer() }
                GlossaryInfo(id: "kcal")
                Button("Add food", systemImage: "plus") { add = true }.buttonStyle(OutlineAction())
            }
            if totals.includesDefaults { Label("Includes default-filled values",systemImage:"clock.badge.checkmark").font(.caption).foregroundStyle(Palette.muted) }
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
            if store.log.activeProvider != nil {
                CoachAssist(store:store,title:"Review my nutrition",prompt:"Review my recent calorie and macro entries against my saved target and training preferences. Point out missing entries and suggest practical food or logging adjustments. Ask for context before proposing a different calorie target.")
            }
        }
        .chartPanel()
        .sheet(isPresented: $showDay) { NutritionDayView(store: store) }
        .sheet(isPresented: $add) { NutritionForm(store: store) }
    }
}

struct NutritionDayView: View {
    let store: WorkoutStore
    @State private var date: Date
    @State private var editing: NutritionEntry?
    @State private var removing: NutritionEntry?
    @State private var add = false

    init(store: WorkoutStore, initialDate: Date = .now) {
        self.store = store
        _date = State(initialValue: initialDate)
    }

    var body: some View {
        NavigationStack {
            List {
                DatePicker("Day", selection: $date, in: ...Date.now, displayedComponents: .date)
                let entries = (store.log.nutritionEntries ?? []).filter { $0.dayKey == DayKey.string(from: date) }
                    .sorted { $0.createdAt < $1.createdAt }
                if entries.isEmpty {
                    ContentUnavailableView("No food logged", systemImage: "fork.knife",
                                           description: Text("Add a food entry for this day."))
                    Button("Add food", systemImage: "plus") { add = true }.buttonStyle(PrimaryButton())
                }
                if !entries.isEmpty, !(store.log.nutrientDefinitions ?? []).isEmpty {
                    Section("Daily Nutrients") {
                        ForEach(store.log.nutrientDefinitions ?? []) { nutrient in
                            let amounts = entries.compactMap { $0.nutrientAmounts?[nutrient.id] }
                            VStack(alignment: .leading) {
                                LabeledContent(nutrient.name, value: amounts.isEmpty ? "Unknown" : amounts.reduce(0, +).formatted() + " " + nutrient.unit)
                                if amounts.count < entries.count {
                                    Text("Unknown in \(entries.count - amounts.count) entries").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                ForEach(entries) { entry in
                    Button { editing = entry } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    entryName(entry).fixedSize(horizontal: true, vertical: false)
                                    Spacer(minLength: 4)
                                    entryCalories(entry).fixedSize(horizontal: true, vertical: false)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    entryName(entry)
                                    entryCalories(entry)
                                }
                            }
                            Text(entry.createdAt.formatted(date: .omitted, time: .shortened)).font(.caption)
                            if entry.isAutomaticDefault == true { Label("Default-filled",systemImage:"clock.badge.checkmark").font(.caption).foregroundStyle(Palette.accent) }
                            if entry.proteinG != nil || entry.carbsG != nil || entry.fatG != nil {
                                Text("Protein \(entry.proteinG.map { $0.formatted() + " g" } ?? "Unknown") · Carbs \(entry.carbsG.map { $0.formatted() + " g" } ?? "Unknown") · Fat \(entry.fatG.map { $0.formatted() + " g" } ?? "Unknown")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(store.log.nutrientDefinitions ?? []) { nutrient in
                                if let value = entry.nutrientAmounts?[nutrient.id] {
                                    Text(nutrient.name + " " + value.formatted() + " " + nutrient.unit).font(.caption)
                                }
                            }
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", role: .destructive) { removing = entry }
                    }
                }
            }
            .workoutFormSurface()
            .navigationTitle("Calories")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DismissButton() }
                ToolbarItem(placement: .primaryAction) { Button("Add", systemImage: "plus") { add = true } }
            }
            .sheet(item: $editing) { NutritionForm(store: store, existing: $0) }
            .sheet(isPresented: $add) { NutritionForm(store: store, initialDate: date) }
            .confirmationDialog(
                "Delete food entry?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                titleVisibility: .visible,
                presenting: removing
            ) { entry in
                Button("Delete food entry", role: .destructive) { store.update { $0.deleteNutrition(entry.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { entry in
                Text("\(foodName(entry)) and its nutrient amounts will be removed from this day.")
            }
        }
    }

    private func foodName(_ entry: NutritionEntry) -> String {
        if let label = entry.label, !label.isEmpty { return label }
        return "Food entry"
    }

    private func entryName(_ entry: NutritionEntry) -> some View {
        Text(foodName(entry)).font(WorkoutDesign.font(.body, bold: true))
    }

    private func entryCalories(_ entry: NutritionEntry) -> some View {
        Text("\(entry.kcal.formatted()) kcal").monospacedDigit()
    }
}

struct NutritionForm: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let existing: NutritionEntry?
    @State private var date: Date
    @State private var mode: NutritionMode
    @State private var label: String
    @State private var kcal: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var failure: String?
    @State private var photo = false
    @State private var extraAmounts: [String: String] = [:]
    @State private var photoAssumptions: String?
    @State private var displayedNutrients: [NutrientDefinition]
    @State private var checked: Set<Input> = []
    @FocusState private var focused: Input?
    private enum Input: Hashable {
        case label, calories, protein, carbs, fat, nutrient(String)
    }

    init(store: WorkoutStore, existing: NutritionEntry? = nil, initialDate: Date = .now, prefill: CoachAction? = nil) {
        self.store = store
        self.existing = existing
        _displayedNutrients = State(initialValue: store.log.nutrients)
        let draft = (try? prefill?.nutritionDraft(existing: existing, initialDate: initialDate))
            ?? NutritionDraft(existing: existing, initialDate: initialDate)
        func field(_ value: Double?) -> String { value?.formatted(.number.grouping(.never)) ?? "" }
        _date = State(initialValue: draft.date)
        _mode = State(initialValue: draft.mode)
        _label = State(initialValue: draft.label ?? "")
        _kcal = State(initialValue: field(draft.kcal))
        _protein = State(initialValue: field(draft.proteinG))
        _carbs = State(initialValue: field(draft.carbsG))
        _fat = State(initialValue: field(draft.fatG))
        _extraAmounts = State(initialValue: (existing?.nutrientAmounts ?? [:]).mapValues { field($0) })
        _photoAssumptions = State(initialValue: existing?.photoAssumptions)
    }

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
                Section {
                    Button("Upload Food Photo", systemImage: "photo") { photo = true }
                    NavigationLink("Manage Nutrients") { NutrientCatalogView(store: store) }
                }
                if let photoAssumptions {
                    Section("Photo Estimate") { Text(photoAssumptions).font(.footnote); Text("Review the estimates before saving.").font(.footnote) }
                }
                if existing?.isAutomaticDefault == true {
                    Text("Saving your changes replaces the automatic fallback with a manually logged entry.").font(.footnote).foregroundStyle(Palette.muted)
                }
                Picker("Entry type", selection: $mode) {
                    Text("Calories only").tag(NutritionMode.calories)
                    Text("Breakdown").tag(NutritionMode.macros)
                }.workoutAdaptivePicker()
                WorkoutField(title: "Label (Optional)", issue: checked.contains(.label) ? issue(.label) : nil,
                             focused: focused == .label, activate: { focused = .label }) {
                    TextField("Label", text: $label, prompt: Text("e.g. Lunch"))
                        .textFieldStyle(.plain).focused($focused, equals: .label).submitLabel(.next)
                        .onSubmit { focused = .calories }
                }
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                if mode == .calories {
                    number("Calories", unit: "kcal", text: $kcal, field: .calories)
                } else {
                    number("Reported Calories (Optional)", unit: "kcal", text: $kcal, field: .calories)
                    number("Protein (Optional)", unit: "g", text: $protein, field: .protein)
                    number("Carbs (Optional)", unit: "g", text: $carbs, field: .carbs)
                    number("Fat (Optional)", unit: "g", text: $fat, field: .fat)
                    Text("Known macros: \((computed ?? 0).formatted()) kcal").font(.headline.monospacedDigit())
                    GlossaryInfo(id: "macros")
                }
                Section("Additional Nutrients") {
                    ForEach(store.log.nutrientDefinitions ?? []) { nutrient in
                        number(nutrient.name + " (Optional)", unit: nutrient.unit, text: Binding(
                            get: { extraAmounts[nutrient.id, default: ""] }, set: { extraAmounts[nutrient.id] = $0 }),
                               field: .nutrient(nutrient.id))
                    }
                }
                if let failure { WorkoutIssue(message: failure) }
            }
            .onChange(of: focused) { old, _ in if let old { checked.insert(old) } }
            .onChange(of: store.log.nutrients) { _, updated in
                let scales: [String: Double] = ["g": 1, "mg": 0.001, "mcg": 0.000001]
                for old in displayedNutrients {
                    guard let new = updated.first(where: { $0.id == old.id }) else { extraAmounts.removeValue(forKey: old.id); continue }
                    if old.unit != new.unit, let text = extraAmounts[old.id], let value = amount(text, maximum: 1000000) {
                        extraAmounts[old.id] = String(value * (scales[old.unit] ?? 1) / (scales[new.unit] ?? 1))
                    }
                }
                displayedNutrients = updated
            }
            .navigationDestination(isPresented: $photo) {
                FoodPhotoView(store: store, date: date) { entry in
                    label = entry.label ?? ""; kcal = String(entry.kcal)
                    mode = .macros
                    protein = entry.proteinG.map(String.init(describing:)) ?? ""
                    carbs = entry.carbsG.map(String.init(describing:)) ?? ""
                    fat = entry.fatG.map(String.init(describing:)) ?? ""
                    extraAmounts = (entry.nutrientAmounts ?? [:]).mapValues { String($0) }
                    photoAssumptions = entry.photoAssumptions
                }
            }
            .workoutFormSurface()
            .navigationTitle(existing == nil ? "Add Nutrition" : "Edit Nutrition")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }

        }
    }

    private func number(_ title: String, unit: String, text: Binding<String>, field: Input) -> some View {
        WorkoutField(title: title, unit: unit, issue: checked.contains(field) ? issue(field) : nil,
                     focused: focused == field, activate: { focused = field }) {
            TextField(title, text: text).textFieldStyle(.plain)
                .keyboardType(.decimalPad).monospacedDigit().focused($focused, equals: field)
        }
    }

    private func issue(_ field: Input) -> String? {
        switch field {
        case .label:
            return label.trimmingCharacters(in: .whitespacesAndNewlines).count <= 40 ? nil : "Use 40 characters or fewer."
        case .calories:
            if mode == .macros && kcal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let computed else { return nil }
                return (computed > 0 && computed <= 10_000) ? nil : "Enter calories or macros that total up to 10,000 kcal."
            }
            return BodyMetricKind.weight.parse(kcal, permitted: 0...10_000).map { $0 > 0 } == true
                ? nil : "Enter a positive total up to 10,000 kcal."
        case .protein: return amount(protein, maximum: 1_000) == nil ? "Enter 0–1,000 g, or leave this blank." : nil
        case .carbs: return amount(carbs, maximum: 1_000) == nil ? "Enter 0–1,000 g, or leave this blank." : nil
        case .fat: return amount(fat, maximum: 1_000) == nil ? "Enter 0–1,000 g, or leave this blank." : nil
        case let .nutrient(id):
            return amount(extraAmounts[id, default: ""], maximum: 1_000_000) == nil
                ? "Enter an amount from 0 to 1,000,000, or leave this blank." : nil
        }
    }

    private func save() {
        let macroFields: [Input] = mode == .macros ? [.protein, .carbs, .fat] : []
        let fields: [Input] = [.label, .calories] + macroFields
            + (store.log.nutrientDefinitions ?? []).map { .nutrient($0.id) }
        checked.formUnion(fields)
        failure = nil
        if let invalid = fields.first(where: { issue($0) != nil }) {
            focused = invalid
            WorkoutAccessibility.announce(issue(invalid) ?? "Check the nutrition entry.")
            return
        }
        let direct = amount(kcal, maximum: 10_000) ?? 0
        let p = amount(protein, maximum: 1_000) ?? 0
        let c = amount(carbs, maximum: 1_000) ?? 0
        let f = amount(fat, maximum: 1_000) ?? 0
        var draft = NutritionDraft(existing: existing, initialDate: date)
        draft.date = date
        draft.label = label
        draft.mode = mode
        draft.kcal = mode == .macros && kcal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : direct
        draft.proteinG = p
        draft.carbsG = c
        draft.fatG = f
        var entry = draft.entry(replacing: existing)
        var extras: [String: Double] = [:]
        for nutrient in store.log.nutrientDefinitions ?? [] {
            let text = extraAmounts[nutrient.id, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            guard let value = amount(text, maximum: 1000000) else { failure = "Enter a valid amount for " + nutrient.name; return }
            extras[nutrient.id] = value
        }
        entry.nutrientAmounts = extras
        entry.photoAssumptions = photoAssumptions
        if mode == .macros, draft.kcal != nil {
            entry.proteinG = protein.isEmpty ? nil : p
            entry.carbsG = carbs.isEmpty ? nil : c
            entry.fatG = fat.isEmpty ? nil : f
        }
        guard entry.isValid else { failure = "Enter a positive total up to 10,000 kcal, macros up to 1,000 g, and a label of 40 characters or fewer."; return }
        var log = store.log
        log.saveNutrition(entry)
        if store.commit(log, reportFailure: false) { WorkoutAccessibility.announce("Nutrition entry saved"); dismiss() }
        else { failure = "The entry couldn’t be saved. Your values are still here." }
    }
}

struct NutritionSettings: View {
    let store: WorkoutStore
    @State private var target = ""
    @State private var failure: String?
    @State private var status: String?

    var body: some View {
        Form {
            NavigationLink("Manage Nutrients") { NutrientCatalogView(store: store) }
            NavigationLink { NutritionDefaultsView(store:store) } label: { Label("Daily nutrition defaults",systemImage:"calendar.badge.clock") }
            WorkoutTextField(title: "Daily Calorie Target", text: $target, unit: "kcal", keyboard: .numberPad)
                .accessibilityLabel("Daily calorie target in kcal")
            if let failure { WorkoutIssue(message: failure) }
            if let status { Label(status, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(Palette.muted) }
            Button("Save target") {
                status = nil
                guard let amount = BodyMetricKind.weight.parse(target, permitted: 1...10000),
                      amount.rounded() == amount else { failure = "Enter a whole number from 1 to 10,000."; return }
                if store.update({ $0.dailyCalorieTarget = Int(amount) }) { failure = nil; status = "Target saved." }
            }
            Button("Clear target") { if store.update({ $0.dailyCalorieTarget = nil }) { target = ""; failure = nil; status = "Target cleared." } }
        }
        .workoutFormSurface()
        .navigationTitle("Nutrition preferences")
        .onAppear { target = store.log.dailyCalorieTarget.map(String.init) ?? "" }
    }
}

struct NutritionInsights: View {
    let store: WorkoutStore
    var endingOn: Date?
    @State private var selectedDate: Date?

    var body: some View {
        let end = endingOn ?? .now
        let visible = InsightsCalculator.nutritionTrend(store.log.nutritionEntries ?? [], endingOn: end)
        VStack(alignment: .leading, spacing: 10) {
            Text("Nutrition").font(Palette.title(.title2))
            Text("Daily calories over 14 days and a seven-day average.").font(.caption).foregroundStyle(Palette.muted)
            if visible.allSatisfy({ $0.totals.kcal == 0 }) {
                Text("No calories logged in this date range.").font(.subheadline).foregroundStyle(Palette.muted)
            } else {
                Chart {
                    ForEach(visible) { point in
                        if let day = DayKey.date(from: point.totals.dayKey) {
                            BarMark(x: .value("Day", day, unit: .day), y: .value("kcal", point.totals.kcal))
                                .foregroundStyle(point.totals.includesDefaults ? Palette.comparison : Palette.accent)
                                .accessibilityLabel(point.totals.dayKey + (point.totals.includesDefaults ? ", default-filled" : ", logged"))
                            LineMark(x: .value("Day", day, unit: .day), y: .value("Average", point.averageKcal))
                                .foregroundStyle(Palette.accent)
                        }
                    }
                }
                .accessibilityChartDescriptor(WorkoutChartDescriptor(title: "Nutrition", summary: "Fourteen days of calorie totals.", unit: "kcal",
                    points: visible.map { .init(label:$0.totals.dayKey + ($0.totals.includesDefaults ? ", default-filled" : ""), value:$0.totals.kcal) }))
                .frame(height: 155).chartXSelection(value: $selectedDate)
                .accessibilityLabel("Daily calories for the last fourteen days with a seven-day average.")
                if visible.contains(where:{$0.totals.includesDefaults || $0.averageIncludesDefaults}) {
                    Label("Includes labeled daily defaults",systemImage:"clock.badge.checkmark").font(.caption).foregroundStyle(Palette.muted)
                }
                let selected = selectedDate.map { DayKey.string(from: $0) } ?? DayKey.string(from: end)
                if let day = visible.first(where: { $0.totals.dayKey == selected })?.totals {
                    Text("\(day.dayKey): \(day.kcal.formatted()) kcal").font(.subheadline.monospacedDigit())
                    if day.includesDefaults { Text("Default-filled values").font(.caption).foregroundStyle(Palette.muted) }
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
