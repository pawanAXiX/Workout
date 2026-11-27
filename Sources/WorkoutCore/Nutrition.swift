import Foundation

package enum NutritionMode: String, Codable, CaseIterable, Sendable {
    case calories, macros
}

package struct NutritionEntry: Codable, Identifiable, Sendable {
    package var nutrientAmounts: [String: Double]?
    package var photoAssumptions: String?
    package var isAutomaticDefault: Bool?
    package var id: UUID
    package var dayKey: String
    package var createdAt: Date
    package var label: String?
    package var mode: NutritionMode
    package var kcal: Double
    package var reportedKcal: Double?
    package var proteinG: Double?
    package var carbsG: Double?
    package var fatG: Double?

    package init(id: UUID = UUID(), date: Date, label: String?, mode: NutritionMode,
                 directKcal: Double?, protein: Double = 0, carbs: Double = 0, fat: Double = 0,
                 calendar: Calendar = .current) {
        self.id = id
        dayKey = DayKey.string(from: date, calendar: calendar)
        createdAt = .now
        self.label = label
        self.mode = mode
        if mode == .calories {
            kcal = directKcal ?? 0
        } else {
            reportedKcal = directKcal
            kcal = directKcal ?? (4 * protein + 4 * carbs + 9 * fat)
            proteinG = protein
            carbsG = carbs
            fatG = fat
        }
    }

    package var isValid: Bool {
        (nutrientAmounts ?? [:]).values.allSatisfy { $0.isFinite && (0...1000000).contains($0) }
            && (photoAssumptions?.count ?? 0) <= 2000 && DayKey.date(from: dayKey) != nil && (label?.count ?? 0) <= 40
            && kcal.isFinite && (0...10_000).contains(kcal) && kcal > 0
            && [proteinG, carbsG, fatG].allSatisfy { $0.map { $0.isFinite && (0...1000).contains($0) } ?? true }
            && (mode == .calories
                || (reportedKcal.map { $0.isFinite && $0 == kcal }
                    ?? (abs(kcal - (4 * (proteinG ?? 0) + 4 * (carbsG ?? 0) + 9 * (fatG ?? 0))) < 0.001)))
    }
}

package struct DailyNutrition: Identifiable, Sendable {
    package let dayKey: String
    package let kcal: Double
    package let protein: Double
    package let carbs: Double
    package let fat: Double
    package let hasMacros: Bool
    package var includesDefaults = false
    package var id: String { dayKey }
}

extension TrainingLog {
    package func nutrition(on date: Date, calendar: Calendar = .current) -> DailyNutrition {
        let key = DayKey.string(from: date, calendar: calendar)
        let entries = (nutritionEntries ?? []).filter { $0.dayKey == key }
        return DailyNutrition(dayKey: key, kcal: entries.reduce(0) { $0 + $1.kcal },
                              protein: entries.reduce(0) { $0 + ($1.proteinG ?? 0) },
                              carbs: entries.reduce(0) { $0 + ($1.carbsG ?? 0) },
                              fat: entries.reduce(0) { $0 + ($1.fatG ?? 0) },
                              hasMacros: entries.contains { $0.proteinG != nil || $0.carbsG != nil || $0.fatG != nil }, includesDefaults: entries.contains { $0.isAutomaticDefault == true })
    }

    package mutating func saveNutrition(_ entry: NutritionEntry) {
        guard entry.isValid else { return }
        var entries = nutritionEntries ?? []
        if entry.isAutomaticDefault != true { entries.removeAll { $0.dayKey == entry.dayKey && $0.isAutomaticDefault == true } }
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
        else { entries.append(entry) }
        nutritionEntries = entries
    }

    package mutating func deleteNutrition(_ id: UUID) {
        nutritionEntries?.removeAll { $0.id == id }
    }
}

extension WorkoutFiles {
    package static func nutritionCSV(_ log: TrainingLog) -> Data {
        let custom = log.nutrientDefinitions ?? []
        let rows = (log.nutritionEntries ?? []).sorted { $0.dayKey < $1.dayKey }.map { entry in
            [entry.dayKey, entry.label ?? "", entry.mode.rawValue, String(entry.kcal),
             entry.proteinG.map { String($0) } ?? "", entry.carbsG.map { String($0) } ?? "", entry.fatG.map { String($0) } ?? "",
             entry.isAutomaticDefault == true ? "daily_default" : (entry.photoAssumptions != nil ? "photo_estimate" : "manual")]
             + custom.map { definition in entry.nutrientAmounts?[definition.id].map { String($0) } ?? "" }
        }
        return encodeCSV([["date", "label", "mode", "kcal", "protein_g", "carbs_g", "fat_g", "source"]
            + custom.map { $0.id + "_" + $0.unit }] + rows)
    }
}

package struct NutritionTrendPoint: Identifiable, Sendable {
    package let totals: DailyNutrition
    package let averageKcal: Double
    package var averageIncludesDefaults = false
    package var id: String { totals.id }
}

extension InsightsCalculator {
    package static func nutritionTrend(_ entries: [NutritionEntry], endingOn date: Date,
                                       calendar: Calendar = .current) -> [NutritionTrendPoint] {
        let dates = (-19...0).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: date)) }
        let totals = nutritionDaily(entries, days: dates, calendar: calendar)
        return totals.indices.dropFirst(6).map { index in
            let average = totals[(index - 6)...index].reduce(0) { $0 + $1.kcal } / 7
            return NutritionTrendPoint(totals:totals[index],averageKcal:average,
                                       averageIncludesDefaults:totals[(index - 6)...index].contains { $0.includesDefaults })
        }
    }

    package static func nutritionDaily(_ entries: [NutritionEntry], days: [Date],
                                       calendar: Calendar = .current) -> [DailyNutrition] {
        let grouped = Dictionary(grouping: entries, by: \.dayKey)
        return days.map { date in
            let key = DayKey.string(from: date, calendar: calendar)
            let values = grouped[key, default: []]
            return DailyNutrition(dayKey: key, kcal: values.reduce(0) { $0 + $1.kcal },
                                  protein: values.reduce(0) { $0 + ($1.proteinG ?? 0) },
                                  carbs: values.reduce(0) { $0 + ($1.carbsG ?? 0) },
                                  fat: values.reduce(0) { $0 + ($1.fatG ?? 0) },
                                  hasMacros: values.contains { $0.proteinG != nil || $0.carbsG != nil || $0.fatG != nil }, includesDefaults: values.contains { $0.isAutomaticDefault == true })
        }
    }
}

package struct NutritionDraft: Sendable {
    package var date: Date
    package var label: String?
    package var mode: NutritionMode
    package var kcal: Double?
    package var proteinG: Double?
    package var carbsG: Double?
    package var fatG: Double?

    package init(existing: NutritionEntry? = nil, initialDate: Date, calendar: Calendar = .current) {
        date = existing.flatMap { DayKey.date(from: $0.dayKey, calendar: calendar) } ?? initialDate
        label = existing?.label
        mode = existing?.mode ?? .calories
        kcal = existing.flatMap { $0.mode == .macros ? $0.reportedKcal : $0.kcal }
        proteinG = existing?.proteinG
        carbsG = existing?.carbsG
        fatG = existing?.fatG
    }

    package func entry(replacing existing: NutritionEntry?, calendar: Calendar = .current) -> NutritionEntry {
        var entry = NutritionEntry(id: existing?.id ?? UUID(), date: date, label: label?.isEmpty == true ? nil : label,
                                   mode: mode, directKcal: kcal, protein: proteinG ?? 0, carbs: carbsG ?? 0, fat: fatG ?? 0,
                                   calendar: calendar)
        if mode == .macros, kcal != nil {
            entry.proteinG = proteinG; entry.carbsG = carbsG; entry.fatG = fatG
        }
        if let existing {
            if mode == .calories, existing.mode == .calories {
                entry.proteinG = existing.proteinG; entry.carbsG = existing.carbsG; entry.fatG = existing.fatG
            }
            entry.createdAt = existing.createdAt
            entry.nutrientAmounts = existing.nutrientAmounts
            entry.photoAssumptions = existing.photoAssumptions
        }
        return entry
    }
}

extension CoachAction {
    package func nutritionDraft(existing: NutritionEntry?, initialDate: Date, calendar: Calendar = .current) throws -> NutritionDraft {
        var draft = NutritionDraft(existing: existing, initialDate: initialDate, calendar: calendar)
        if let day {
            guard let date = DayKey.date(from: day, calendar: calendar), DayKey.string(from: date, calendar: calendar) == day else {
                throw FileFormatError.message("Use a valid YYYY-MM-DD date.")
            }
            draft.date = date
        }
        let macros = [proteinG, carbsG, fatG]
        let hasMacros = macros.contains { $0 != nil }
        draft.mode = nutritionMode ?? (hasMacros ? .macros : draft.mode)
        if draft.mode == .calories, hasMacros || deriveCalories == true {
            throw FileFormatError.message("Choose a macro breakdown to set macros or derive the calorie total.")
        }
        if deriveCalories == true, kcal != nil {
            throw FileFormatError.message("Choose either reported calories or a calorie total derived from macros.")
        }
        if kind == .logNutrition, hasMacros, kcal != nil, macros.contains(where: { $0 == nil }) {
            throw FileFormatError.message("When supplying calories with macros, include protein, carbs and fat.")
        }
        if let label { draft.label = label }
        if let proteinG { draft.proteinG = proteinG }
        if let carbsG { draft.carbsG = carbsG }
        if let fatG { draft.fatG = fatG }
        if deriveCalories == true { draft.kcal = nil }
        else if let kcal { draft.kcal = kcal }
        else if draft.mode == .calories { draft.kcal = existing?.kcal }
        return draft
    }
}
