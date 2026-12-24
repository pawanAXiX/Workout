import Foundation

package enum DayKey {
    package static func string(from date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    package static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              string(from: date, calendar: calendar) == key else { return nil }
        return date
    }
}

package enum ProgressionMethod: String, Codable, Sendable {
    case adaptive, classic
}

package struct ProjectionSettings: Codable, Sendable {
    package var progressionMethod: ProgressionMethod?
    package var equipmentProfiles: [EquipmentProfile]?
    package var selectedEquipmentProfileID: UUID?
    package var nutritionDefaults: NutritionDefaults?
    package var platePreferences: PlatePreferences?
    package var trainingPreferences: TrainingPreferences?
    package var projectionStartDayKey: String?
    package var projectionStartMode: String?

    package init() {}

    package func startDate(today: Date, calendar: Calendar = .current) -> Date {
        let start = projectionStartDayKey.flatMap { DayKey.date(from: $0, calendar: calendar) } ?? today
        return max(calendar.startOfDay(for: start), calendar.startOfDay(for: today))
    }

    package var fromFirst: Bool { projectionStartMode == "step1" }
}

extension TrainingLog {
    package func projection(today: Date, calendar: Calendar = .current) -> [DayProjection] {
        let preferences = settings ?? ProjectionSettings()
        var source = preferences.fromFirst ? TrainingLog(program: program) : self
        source.dayPlanOverrides = dayPlanOverrides
        return source.project(from: preferences.startDate(today: today, calendar: calendar), calendar: calendar)
    }

    package func projectionPreview(start: Date? = nil, fromFirst: Bool? = nil, today: Date = .now,
                                   calendar: Calendar = .current) -> [DayProjection] {
        guard start != nil || fromFirst != nil else { return projection(today: today, calendar: calendar) }
        let preferences = settings ?? ProjectionSettings()
        var copy = self
        copy.setProjection(date: start ?? preferences.startDate(today: today, calendar: calendar),
                           fromFirst: fromFirst ?? preferences.fromFirst, today: today, calendar: calendar)
        return copy.projection(today: today, calendar: calendar)
    }

    package mutating func setProjection(date: Date?, fromFirst: Bool, today: Date = .now,
                                        calendar: Calendar = .current) {
        var preferences = settings ?? ProjectionSettings()
        preferences.projectionStartDayKey = date.map {
            DayKey.string(from: max(calendar.startOfDay(for: $0), calendar.startOfDay(for: today)), calendar: calendar)
        }
        preferences.projectionStartMode = fromFirst ? "step1" : "current"
        settings = preferences
    }
}
