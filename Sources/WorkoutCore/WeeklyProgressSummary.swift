import Foundation

package struct WeeklyProgressSummary: Sendable {
    package struct Period: Sendable {
        package let dates: ClosedRange<Date>
        package let workouts: Int
        package let workingSets: Int
        package let weightedSets: Int
        package let weightedVolumeKg: Double?

        fileprivate init(dates: ClosedRange<Date>, entries: [WorkoutEntry]) {
            self.dates = dates
            workouts = entries.count
            workingSets = entries.reduce(0) { $0 + $1.setCount }
            weightedSets = entries.reduce(0) { count, entry in
                count + entry.session.exercises.reduce(0) { total, exercise in
                    total + entry.workingSets(for: exercise).lazy.filter { ($0.weight ?? 0) > 0 && $0.reps > 0 }.count
                }
            }
            let volume = entries.reduce(0) { $0 + $1.volume }
            weightedVolumeKg = volume > 0 && volume.isFinite ? volume : nil
        }
    }

    package let current: Period
    package let previous: Period

    package init(log: TrainingLog, date: Date = .now, calendar: Calendar = .current) {
        let windows = TrainingWeekWindows(log: log, date: date, calendar: calendar)
        current = Period(dates: windows.currentDates, entries: windows.currentEntries)
        previous = Period(dates: windows.previousDates, entries: windows.previousEntries)
    }
}

/// Adjacent seven-day windows of completed workouts, grouped by local start date.
struct TrainingWeekWindows {
    let currentDates: ClosedRange<Date>
    let previousDates: ClosedRange<Date>
    let currentEntries: [WorkoutEntry]
    let previousEntries: [WorkoutEntry]

    init(log: TrainingLog, date: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: date)
        func day(_ offset: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: today) ?? today)
        }
        let currentStart = day(-6)
        let previousStart = day(-13)
        let previousEnd = day(-7)
        currentDates = currentStart...today
        previousDates = previousStart...previousEnd

        let completed = log.visibleHistory.filter {
            !$0.session.isRest && $0.completed.map { $0 <= date } == true && $0.started <= date
        }
        currentEntries = completed.filter { $0.started >= currentStart }
        previousEntries = completed.filter { $0.started >= previousStart && $0.started < currentStart }
    }
}
