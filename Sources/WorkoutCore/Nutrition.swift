import Foundation

package enum NutritionMode: String, Codable, CaseIterable, Sendable {
    case calories, macros
}

package struct NutritionEntry: Codable, Identifiable, Sendable {
    package var id: UUID
    package var dayKey: String
    package var createdAt: Date
    package var label: String?
    package var mode: NutritionMode
    package var kcal: Double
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
            kcal = 4 * protein + 4 * carbs + 9 * fat
            proteinG = protein
            carbsG = carbs
            fatG = fat
        }
    }

    package var isValid: Bool {
        DayKey.date(from: dayKey) != nil && (label?.count ?? 0) <= 40
            && kcal.isFinite && (0...10_000).contains(kcal) && kcal > 0
            && [proteinG, carbsG, fatG].allSatisfy { $0.map { $0.isFinite && (0...1000).contains($0) } ?? true }
            && (mode == .calories || abs(kcal - (4 * (proteinG ?? 0) + 4 * (carbsG ?? 0) + 9 * (fatG ?? 0))) < 0.001)
    }
}

package struct DailyNutrition: Identifiable, Sendable {
    package let dayKey: String
    package let kcal: Double
    package let protein: Double
    package let carbs: Double
    package let fat: Double
    package let hasMacros: Bool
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
                              hasMacros: entries.contains { $0.mode == .macros })
    }

    package mutating func saveNutrition(_ entry: NutritionEntry) {
        guard entry.isValid else { return }
        var entries = nutritionEntries ?? []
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
        let rows = (log.nutritionEntries ?? []).sorted { $0.dayKey < $1.dayKey }.map {
            [$0.dayKey, $0.label ?? "", $0.mode.rawValue, String($0.kcal),
             $0.proteinG.map { String($0) } ?? "", $0.carbsG.map { String($0) } ?? "", $0.fatG.map { String($0) } ?? ""]
        }
        return encodeCSV([["date", "label", "mode", "kcal", "protein_g", "carbs_g", "fat_g"]] + rows)
    }
}

extension InsightsCalculator {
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
                                  hasMacros: values.contains { $0.mode == .macros })
        }
    }
}
