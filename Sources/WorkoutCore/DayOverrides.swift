import Foundation

package struct DayPlanOverride: Codable, Sendable {
    package var dayKey: String
    package var stepIndex: Int
    package var createdAt: Date
    package var stepID: UUID?
}

extension TrainingLog {
    package func overrides() -> [DayPlanOverride] { dayPlanOverrides ?? [] }

    package func override(on date: Date, calendar: Calendar = .current) -> DayPlanOverride? {
        guard !hasCompletedWorkout(on: date, calendar: calendar) else { return nil }
        let key = DayKey.string(from: date, calendar: calendar)
        return overrides().last { entry in
            entry.dayKey == key && program.steps.indices.contains(entry.stepIndex)
                && (entry.stepID == nil || program.steps[entry.stepIndex].id == entry.stepID)
        }
    }

    package func hasCompletedWorkout(on date: Date, calendar: Calendar = .current) -> Bool {
        visibleHistory.contains { !$0.session.isRest && calendar.isDate($0.started, inSameDayAs: date) }
    }

    package func resolvedStep(on date: Date, calendar: Calendar = .current) -> Int {
        override(on: date, calendar: calendar)?.stepIndex ?? scheduledStep(on: date, calendar: calendar)
    }

    package func scheduleChangeIssue(on date: Date, today: Date = .now,
                                     calendar: Calendar = .current) -> String? {
        if calendar.startOfDay(for: date) < calendar.startOfDay(for: today) {
            return "Choose a date from today onward."
        }
        if active != nil && calendar.isDate(date, inSameDayAs: today) {
            return "Today’s workout is active. Change a future day, or finish/discard the workout first."
        }
        if isClosed(on: date, calendar: calendar) {
            return "The gym is closed on that date. Choose another day."
        }
        if hasCompletedWorkout(on: date, calendar: calendar) {
            return "That day’s workout is already completed and cannot be changed."
        }
        return nil
    }

    package func canChangeWorkout(on date: Date, today: Date = .now, calendar: Calendar = .current) -> Bool {
        scheduleChangeIssue(on: date, today: today, calendar: calendar) == nil
    }

    @discardableResult
    package mutating func setOverride(on date: Date, step: Int?, today: Date = .now,
                                     calendar: Calendar = .current) -> Bool {
        guard canChangeWorkout(on: date, today: today, calendar: calendar), step.map({ program.steps.indices.contains($0) }) ?? true else { return false }
        let key = DayKey.string(from: date, calendar: calendar)
        var entries = overrides().filter { $0.dayKey != key }
        if let step {
            entries.append(.init(dayKey: key, stepIndex: step, createdAt: today, stepID: program.steps[step].id))
        }
        dayPlanOverrides = entries
        return true
    }

    package mutating func purgeOverrides(before date: Date, calendar: Calendar = .current) {
        let key = DayKey.string(from: date, calendar: calendar)
        dayPlanOverrides = dayPlanOverrides?.filter { $0.dayKey >= key }
    }

    // Recover only rest overrides which have elapsed. Missed training overrides never move the pointer.
    package mutating func reconcileRestOverrides(on date: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: date)
        for item in overrides().sorted(by: { $0.dayKey < $1.dayKey }) {
            guard program.steps.indices.contains(item.stepIndex),
                  item.stepID == nil || program.steps[item.stepIndex].id == item.stepID,
                  program.steps[item.stepIndex].isRest,
                  let day = DayKey.date(from: item.dayKey, calendar: calendar), day < today,
                  !isClosed(on: day, calendar: calendar),
                  !isPaused(on: day, calendar: calendar),
                  !visibleHistory.contains(where: { calendar.isDate($0.started, inSameDayAs: day) }),
                  state.lastCompletedDate.map({ calendar.startOfDay(for: $0) < day }) ?? true else { continue }
            var progress = state
            progress.pointer = item.stepIndex
            progress.restReadyOn = day
            states[program.id] = progress
            reconcileNaturalRest(on: date, calendar: calendar)
        }
    }
}
