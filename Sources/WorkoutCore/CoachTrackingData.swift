import Foundation

enum CoachTrackingData {
    static func nutrition(_ action: CoachAction, log: TrainingLog) throws -> String {
        guard (log.coachPrivacy ?? CoachPrivacy()).nutrition else {
            throw FileFormatError.message("Nutrition sharing is off in Coach settings.")
        }
        let defaultDay = action.fromDay == nil && action.toDay == nil ? DayKey.string(from: .now) : nil
        let range = try CoachDateFilter(action, defaultDay: defaultDay)
        let entries = (log.nutritionEntries ?? []).filter { range.includes($0.dayKey) }
            .sorted { ($0.dayKey, $0.createdAt) > ($1.dayKey, $1.createdAt) }
        let days = Array(Set(entries.map(\.dayKey))).sorted(by: >)
        let totals = InsightsCalculator.nutritionDaily(entries, days: days.prefix(60).compactMap { DayKey.date(from: $0) })
        return try json([
            "nutrientCatalog": .array(log.nutrients.map { .object(["id": .string($0.id), "name": .string($0.name), "unit": .string($0.unit)]) }),
            "dailyCalorieTarget": log.dailyCalorieTarget.map { .number(Double($0)) } ?? .null,
            "matchingEntries": .number(Double(entries.count)),
            "matchingDays": .number(Double(days.count)),
            "days": .array(totals.map { .object(["day": .string($0.dayKey), "kcal": .number($0.kcal), "includesDefaultFilledValues":.bool($0.includesDefaults),
                                                "proteinG": $0.hasMacros ? .number($0.protein) : .null,
                                                "carbsG": $0.hasMacros ? .number($0.carbs) : .null,
                                                "fatG": $0.hasMacros ? .number($0.fat) : .null]) }),
            "latestEntries": .array(entries.prefix(60).map {
                .object(["entryID": .string($0.id.uuidString), "day": .string($0.dayKey),
                         "nutrientAmounts": .object(($0.nutrientAmounts ?? [:]).mapValues(ContextValue.number)),
                         "label": $0.label.map(ContextValue.string) ?? .null, "kcal": .number($0.kcal),
                         "proteinG": $0.proteinG.map(ContextValue.number) ?? .null,
                         "carbsG": $0.carbsG.map(ContextValue.number) ?? .null,
                         "fatG": $0.fatG.map(ContextValue.number) ?? .null,"source":.string($0.isAutomaticDefault == true ? "dailyDefault" : "manual")])
            })
        ])
    }

    static func measurements(_ action: CoachAction, log: TrainingLog) throws -> String {
        guard (log.coachPrivacy ?? CoachPrivacy()).body else {
            throw FileFormatError.message("Body measurement sharing is off in Coach settings.")
        }
        let range = try CoachDateFilter(action)
        let metric = BodyMetricKind.allCases.first { $0.rawValue.caseInsensitiveCompare(action.metric ?? "") == .orderedSame }
        if action.metric != nil && metric == nil {
            throw FileFormatError.message("Choose Weight, Height, Waist, or Body fat.")
        }
        let entries = log.metrics.filter {
            !$0.record.isDeleted && (metric == nil || $0.kind == metric) && range.includes(DayKey.string(from: $0.date))
        }.sorted { $0.date > $1.date }
        return try json([
            "matchingMeasurements": .number(Double(entries.count)),
            "latestMeasurements": .array(entries.prefix(60).map {
                .object(["id":.string($0.id.uuidString),"day": .string(DayKey.string(from: $0.date)), "metric": .string($0.kind.rawValue),
                         "unit": .string($0.kind.unit), "value": .number($0.value)])
            })
        ])
    }

    private static func json(_ result: [String: ContextValue]) throws -> String {
        String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
    }
}

struct CoachDateFilter {
    let start: String?
    let end: String?

    init(_ action: CoachAction, defaultDay: String? = nil, calendar: Calendar = .current) throws {
        start = action.day ?? action.fromDay ?? defaultDay
        end = action.day ?? action.toDay ?? defaultDay
        for day in [start, end].compactMap({ $0 }) {
            guard let date = DayKey.date(from: day, calendar: calendar), DayKey.string(from: date, calendar: calendar) == day else {
                throw FileFormatError.message("Use a valid YYYY-MM-DD date.")
            }
        }
        if let start, let end, start > end { throw FileFormatError.message("The date range is reversed.") }
    }

    func includes(_ day: String) -> Bool {
        (start.map { day >= $0 } ?? true) && (end.map { day <= $0 } ?? true)
    }
}
