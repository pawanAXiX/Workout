import Foundation
import Testing
@testable import WorkoutCore

private let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
    return calendar
}()

private let sunday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!

private func day(_ offset: Int) -> Date {
    calendar.date(byAdding: .day, value: offset, to: sunday)!
}

private func scopeComplete(_ log: inout TrainingLog, offset: Int) {
    log.advance(on: day(offset), calendar: calendar)
    guard let lift = log.active?.session.exercises.first else { return }
    log.record(.init(reps: 8, weight: 20), for: lift.id, at: day(offset))
    log.finish(on: day(offset), calendar: calendar)
}

private struct ScopeLogSnapshot: Encodable {
    let selectedProgramID: UUID
    let programs: [Program]
    let state: ProgramState
    let active: WorkoutEntry?
    let suspendedWorkouts: [WorkoutEntry]?
    let history: [WorkoutEntry]
    let dayPlanOverrides: [DayPlanOverride]?
    let restDeadline: Date?
}

private func scopeSnapshot(_ log: TrainingLog) throws -> Data {
    let snapshot = ScopeLogSnapshot(
        selectedProgramID: log.selectedProgramID,
        programs: log.programs,
        state: log.state,
        active: log.active,
        suspendedWorkouts: log.suspendedWorkouts,
        history: log.history,
        dayPlanOverrides: log.dayPlanOverrides,
        restDeadline: log.restDeadline
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(snapshot)
}

private func scopeJSON<T: Encodable>(_ value: T) throws -> String {
    String(decoding: try WorkoutFiles.json(value), as: UTF8.self)
}

private func scopeErrorMessage(_ body: () throws -> Any) -> String? {
    do {
        _ = try body()
        return nil
    } catch let error as FileFormatError {
        return error.errorDescription ?? "\(error)"
    } catch {
        return error.localizedDescription
    }
}

private func scopeChangeAction(day: String? = nil, program: String? = nil,
                               step: String? = nil, position: Int? = nil) -> CoachAction {
    CoachAction(kind: .changeWorkout, program: program, step: step, day: day, position: position)
}

private func scopeSequenceMessage(_ json: String, log: TrainingLog, dayKey: String) -> CoachMessage {
    var message = CoachMessage(role: .assistant, text: "```myworkout-tools\n" + json + "\n```")
    message.captureActionContext(in: log, day: dayKey)
    return message
}

private func scopeJSONObject(_ text: String) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

private func scopeScheduleRows(_ log: TrainingLog, now: Date) throws -> [[String: Any]] {
    let action = try #require(LocalCoachTools.decode(["kind": "getSchedule"]))
    let output = try CoachSchedule.read(action, log: log, now: now, calendar: calendar)
    let object = try scopeJSONObject(output)
    return try #require(object["days"] as? [[String: Any]])
}

private func scopeScheduleRow(_ rows: [[String: Any]], day date: Date) -> [String: Any]? {
    let key = DayKey.string(from: date, calendar: calendar)
    return rows.first { $0["day"] as? String == key }
}

@Suite("CoachScheduleScope") struct CoachScheduleScopeTests {
    @Test func coachScheduleScopeChangeIssueMessagesAndCanChangeAgreement() throws {
        var log = TrainingLog()
        #expect(log.scheduleChangeIssue(on: day(-2), today: sunday, calendar: calendar) == "Choose a date from today onward.")
        #expect(!log.canChangeWorkout(on: day(-2), today: sunday, calendar: calendar))
        #expect(log.scheduleChangeIssue(on: sunday, today: sunday, calendar: calendar) == nil)
        #expect(log.canChangeWorkout(on: sunday, today: sunday, calendar: calendar))
        #expect(log.scheduleChangeIssue(on: day(6), today: sunday, calendar: calendar) == "The gym is closed on that date. Choose another day.")
        #expect(!log.canChangeWorkout(on: day(6), today: sunday, calendar: calendar))
        // Past takes precedence even on a closed weekday.
        #expect(log.scheduleChangeIssue(on: day(-1), today: sunday, calendar: calendar) == "Choose a date from today onward.")

        var activeLog = log
        activeLog.advance(on: sunday, calendar: calendar)
        #expect(activeLog.scheduleChangeIssue(on: sunday, today: sunday, calendar: calendar) == "Today’s workout is active. Change a future day, or finish/discard the workout first.")
        #expect(!activeLog.canChangeWorkout(on: sunday, today: sunday, calendar: calendar))
        #expect(activeLog.scheduleChangeIssue(on: day(1), today: sunday, calendar: calendar) == nil)
        #expect(activeLog.canChangeWorkout(on: day(1), today: sunday, calendar: calendar))
        #expect(activeLog.scheduleChangeIssue(on: day(6), today: sunday, calendar: calendar) == "The gym is closed on that date. Choose another day.")
        #expect(activeLog.scheduleChangeIssue(on: day(-2), today: sunday, calendar: calendar) == "Choose a date from today onward.")

        var completed = TrainingLog()
        scopeComplete(&completed, offset: 0)
        #expect(completed.hasCompletedWorkout(on: day(0), calendar: calendar))
        #expect(completed.scheduleChangeIssue(on: day(0), today: sunday, calendar: calendar) == "That day’s workout is already completed and cannot be changed.")
        #expect(!completed.canChangeWorkout(on: day(0), today: sunday, calendar: calendar))
        // Past takes precedence over a completed workout.
        #expect(completed.scheduleChangeIssue(on: day(0), today: day(1), calendar: calendar) == "Choose a date from today onward.")
    }

    @Test func coachScheduleScopeActiveWorkoutAllowsFutureOverrideAndScheduleGate() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        let day2Key = DayKey.string(from: day(2), calendar: calendar)
        log = try scopeChangeAction(day: day2Key, step: steps[3].name)
            .applying(to: log, now: sunday, calendar: calendar).0
        let existingOverride = try #require(log.override(on: day(2), calendar: calendar))

        log.advance(on: sunday, calendar: calendar)
        let activeBefore = try #require(log.active)
        let lift = try #require(activeBefore.session.exercises.first)
        log.record(.init(reps: 8, weight: 20), for: lift.id, at: sunday)
        let runningActive = try #require(log.active)
        let activeJSON = try scopeJSON(runningActive)
        let activeSessionJSON = try scopeJSON(runningActive.session)
        let programBefore = log.program
        let programJSON = try scopeJSON(programBefore)
        let originalSnapshot = try scopeSnapshot(log)

        let tomorrowKey = DayKey.string(from: day(1), calendar: calendar)
        let action = scopeChangeAction(day: tomorrowKey, step: steps[5].name)
        let (changed, result) = try action.applying(to: log, now: sunday, calendar: calendar)
        #expect(result == "Scheduled \(steps[5].name) for \(tomorrowKey).")
        let tomorrowOverride = try #require(changed.override(on: day(1), calendar: calendar))
        #expect(tomorrowOverride.stepIndex == 5)
        #expect(tomorrowOverride.stepID == steps[5].id)
        #expect(changed.overrides().count == 2)

        let retained = try #require(changed.override(on: day(2), calendar: calendar))
        #expect(retained.dayKey == existingOverride.dayKey)
        #expect(retained.stepIndex == existingOverride.stepIndex)
        #expect(retained.createdAt == existingOverride.createdAt)
        #expect(retained.stepID == existingOverride.stepID)
        #expect(changed.override(on: day(0), calendar: calendar) == nil)
        #expect(changed.override(on: day(3), calendar: calendar) == nil)

        let changedActive = try #require(changed.active)
        #expect(changedActive.id == runningActive.id)
        #expect(changedActive.session.id == runningActive.session.id)
        #expect(changedActive.session.name == runningActive.session.name)
        #expect(changedActive.session.exercises.map(\.id) == runningActive.session.exercises.map(\.id))
        #expect(try scopeJSON(changedActive) == activeJSON)
        #expect(try scopeJSON(changedActive.session) == activeSessionJSON)
        #expect(changed.program.record == programBefore.record)
        #expect(changed.program.planRevision == programBefore.planRevision)
        #expect(changed.program.steps.map(\.id) == programBefore.steps.map(\.id))
        #expect(changed.program.steps.map(\.name) == programBefore.steps.map(\.name))
        #expect(try scopeJSON(changed.program) == programJSON)
        #expect(changed.isValid)
        #expect(try scopeSnapshot(log) == originalSnapshot)

        let rows = try scopeScheduleRows(changed, now: sunday)
        let tomorrowRow = try #require(scopeScheduleRow(rows, day: day(1)))
        #expect(tomorrowRow["kind"] as? String == "workout")
        #expect(tomorrowRow["overridden"] as? Bool == true)
        #expect(tomorrowRow["step"] as? String == steps[5].name)
        #expect(tomorrowRow["canChange"] as? Bool == true)
        #expect(tomorrowRow["changeBlockedReason"] == nil)

        let todayRow = try #require(scopeScheduleRow(rows, day: sunday))
        #expect(todayRow["kind"] as? String == "workout")
        #expect(todayRow["step"] as? String == runningActive.session.name)
        #expect(todayRow["canChange"] as? Bool == false)
        #expect(todayRow["changeBlockedReason"] as? String == "Today’s workout is active. Change a future day, or finish/discard the workout first.")
    }

    @Test func coachScheduleScopeReplacesEmptyActiveWorkoutWithoutChangingFutureRoutine() throws {
        var log = TrainingLog()
        let originalSteps = try scopeJSON(log.program.steps)
        log.advance(on: sunday, calendar: calendar)
        let before = try #require(log.active)
        let target = log.program.steps.firstIndex(where: { $0.id != before.session.id && !$0.isRest })!
        let action = CoachAction(kind: .changeWorkout, step: log.program.steps[target].name)
        let (changed, result) = try action.applying(to: log, now: sunday, calendar: calendar)
        #expect(result.contains("Changed the running workout"))
        #expect(changed.active?.session.id == before.session.id)
        #expect(changed.active?.setCount == 0)
        #expect(try scopeJSON(changed.program.steps) == originalSteps)
        #expect(changed.isValid)
    }

    @Test func coachScheduleScopePreservesLoggedSetsWhenReplacingActiveWorkout() throws {
        var log = TrainingLog()
        log.advance(on: sunday, calendar: calendar)
        let lift = try #require(log.active?.session.exercises.first)
        log.record(.init(reps: 8, weight: 20), for: lift.id, at: sunday)
        let target = log.program.steps.first(where: { $0.id != log.active?.session.id && !$0.isRest })!
        let action = CoachAction(kind: .changeWorkout, step: target.name)
        let (changed, _) = try action.applying(to: log, now: sunday, calendar: calendar)
        #expect(changed.active?.setCount == 1)
        #expect(changed.active?.session.name == target.name)
        #expect(changed.isValid)
    }

    @Test func coachScheduleScopeActiveReplacementInvalidatesStaleContextButFutureOverrideRemainsAllowed() throws {
        var log = TrainingLog()
        log.advance(on: sunday, calendar: calendar)
        let running = try #require(log.active)
        var message = scopeSequenceMessage("""
        {"actions":[
          {"kind":"changeWorkout","step":"\(log.program.steps.first(where: { $0.id != running.session.id && !$0.isRest })!.name)"},
          {"kind":"changeWorkout","day":"\(DayKey.string(from: day(1), calendar: calendar))","step":"\(log.program.steps[2].name)"}
        ]}
        """, log: log, dayKey: DayKey.string(from: sunday, calendar: calendar))
        let replacement = try #require(log.program.steps.first(where: { $0.id != running.session.id && !$0.isRest }))
        let updated = try CoachAction(kind: .changeWorkout, step: replacement.name).applying(to: log, now: sunday, calendar: calendar).0
        let sequence = try #require(message.pendingActionSequence)
        let error = try #require(scopeErrorMessage {
            try sequence.applying(to: updated, from: message, now: sunday, calendar: calendar)
        })
        #expect(error.contains("Sets were added or changed"))

        var futureOnly = scopeSequenceMessage("""
        {"actions":[
          {"kind":"changeWorkout","day":"\(DayKey.string(from: day(1), calendar: calendar))","step":"\(log.program.steps[2].name)"},
          {"kind":"changeWorkout","day":"\(DayKey.string(from: day(2), calendar: calendar))","step":"\(log.program.steps[3].name)"}
        ]}
        """, log: log, dayKey: DayKey.string(from: sunday, calendar: calendar))
        #expect(try #require(futureOnly.pendingActionSequence).applying(to: updated, from: futureOnly, now: sunday, calendar: calendar).results.count == 2)
    }

    @Test func coachScheduleScopeActiveWorkoutRejectsTodayAndPickerGate() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        log.advance(on: sunday, calendar: calendar)
        let active = try #require(log.active)
        let activeJSON = try scopeJSON(active)
        let todayKey = DayKey.string(from: sunday, calendar: calendar)
        let action = scopeChangeAction(day: todayKey, step: steps[2].name)
        let (changed, result) = try action.applying(to: log, now: sunday, calendar: calendar)
        #expect(result.contains("Changed the running workout"))
        #expect(log.override(on: sunday, calendar: calendar) == nil)
        #expect(log.dayPlanOverrides == nil)
        #expect(changed.active?.session.id == active.session.id)
        #expect(changed.active?.setCount == 0)
        #expect(try scopeJSON(log.active) == activeJSON)

        #expect(log.canChangeWorkout(on: sunday, today: sunday, calendar: calendar) == false)
        #expect(log.canChangeWorkout(on: day(1), today: sunday, calendar: calendar) == true)
        #expect(log.scheduleChangeIssue(on: day(1), today: sunday, calendar: calendar) == nil)
    }

    @Test func coachScheduleScopeOverridesAreScopedToExactDayAndPreserveProgram() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        let programBefore = log.program
        let programJSON = try scopeJSON(programBefore)
        let day1 = DayKey.string(from: day(1), calendar: calendar)
        let day2 = DayKey.string(from: day(2), calendar: calendar)
        let day3 = DayKey.string(from: day(3), calendar: calendar)

        let first = scopeChangeAction(day: day1, step: steps[1].name)
        let (afterFirst, firstResult) = try first.applying(to: log, now: sunday, calendar: calendar)
        #expect(firstResult == "Scheduled \(steps[1].name) for \(day1).")
        #expect(afterFirst.override(on: day(1), calendar: calendar)?.stepIndex == 1)
        #expect(afterFirst.override(on: day(1), calendar: calendar)?.stepID == steps[1].id)
        #expect(afterFirst.override(on: day(2), calendar: calendar) == nil)
        #expect(afterFirst.override(on: day(3), calendar: calendar) == nil)
        #expect(afterFirst.dayPlanOverrides?.count == 1)
        #expect(try scopeJSON(afterFirst.program) == programJSON)
        #expect(afterFirst.program.record == programBefore.record)
        #expect(afterFirst.program.planRevision == programBefore.planRevision)
        #expect(afterFirst.program.steps.map(\.id) == programBefore.steps.map(\.id))
        #expect(afterFirst.isValid)

        let second = scopeChangeAction(day: day2, position: 3)
        let (afterSecond, secondResult) = try second.applying(to: afterFirst, now: sunday, calendar: calendar)
        #expect(secondResult == "Scheduled \(steps[2].name) for \(day2).")
        let day1Override = try #require(afterSecond.override(on: day(1), calendar: calendar))
        #expect(day1Override.stepIndex == 1)
        #expect(day1Override.stepID == steps[1].id)
        let day2Before = try #require(afterSecond.override(on: day(2), calendar: calendar))
        #expect(day2Before.stepIndex == 2)
        #expect(day2Before.stepID == steps[2].id)
        #expect(afterSecond.override(on: day(3), calendar: calendar) == nil)
        #expect(afterSecond.dayPlanOverrides?.count == 2)
        #expect(try scopeJSON(afterSecond.program) == programJSON)
        #expect(afterSecond.isValid)

        let changeDay1 = scopeChangeAction(day: day1, step: steps[3].name)
        let (afterChange, changeResult) = try changeDay1.applying(to: afterSecond, now: sunday, calendar: calendar)
        #expect(changeResult == "Scheduled \(steps[3].name) for \(day1).")
        let changedDay1 = try #require(afterChange.override(on: day(1), calendar: calendar))
        #expect(changedDay1.stepIndex == 3)
        #expect(changedDay1.stepID == steps[3].id)
        let day2AfterChange = try #require(afterChange.override(on: day(2), calendar: calendar))
        #expect(day2AfterChange.dayKey == day2Before.dayKey)
        #expect(day2AfterChange.stepIndex == day2Before.stepIndex)
        #expect(day2AfterChange.createdAt == day2Before.createdAt)
        #expect(day2AfterChange.stepID == day2Before.stepID)
        #expect(afterChange.dayPlanOverrides?.count == 2)
        #expect(try scopeJSON(afterChange.program) == programJSON)
        #expect(afterChange.isValid)

        let clearDay1 = scopeChangeAction(day: day1)
        let (afterClear, clearResult) = try clearDay1.applying(to: afterChange, now: sunday, calendar: calendar)
        #expect(clearResult == "Cleared the workout override for \(day1).")
        #expect(afterClear.override(on: day(1), calendar: calendar) == nil)
        let day2AfterClear = try #require(afterClear.override(on: day(2), calendar: calendar))
        #expect(day2AfterClear.dayKey == day2Before.dayKey)
        #expect(day2AfterClear.stepIndex == day2Before.stepIndex)
        #expect(day2AfterClear.createdAt == day2Before.createdAt)
        #expect(day2AfterClear.stepID == day2Before.stepID)
        #expect(afterClear.override(on: day(3), calendar: calendar) == nil)
        #expect(afterClear.dayPlanOverrides?.count == 1)
        #expect(try scopeJSON(afterClear.program) == programJSON)
        #expect(afterClear.isValid)
    }

    @Test func coachScheduleScopeChangeWorkoutRejectsInvalidTargetsAtomically() throws {
        let steps = TrainingLog().program.steps
        var log = TrainingLog()
        let day2 = DayKey.string(from: day(2), calendar: calendar)
        log = try scopeChangeAction(day: day2, step: steps[2].name)
            .applying(to: log, now: sunday, calendar: calendar).0
        let existing = try #require(log.override(on: day(2), calendar: calendar))
        let baseline = try scopeSnapshot(log)
        let day3 = DayKey.string(from: day(3), calendar: calendar)

        let past = scopeChangeAction(day: DayKey.string(from: day(-2), calendar: calendar), step: steps[1].name)
        #expect(scopeErrorMessage {
            try past.applying(to: log, now: sunday, calendar: calendar)
        } == "Choose a date from today onward.")
        #expect(try scopeSnapshot(log) == baseline)

        #expect(log.isClosed(on: day(6), calendar: calendar))
        let closed = scopeChangeAction(day: DayKey.string(from: day(6), calendar: calendar), step: steps[1].name)
        #expect(scopeErrorMessage {
            try closed.applying(to: log, now: sunday, calendar: calendar)
        } == "The gym is closed on that date. Choose another day.")
        #expect(try scopeSnapshot(log) == baseline)

        let badStep = scopeChangeAction(day: day3, step: "Imaginary Workout")
        #expect(scopeErrorMessage {
            try badStep.applying(to: log, now: sunday, calendar: calendar)
        } != nil)
        #expect(try scopeSnapshot(log) == baseline)
        #expect(log.override(on: day(3), calendar: calendar) == nil)

        for position in [0, 999] {
            let badPosition = scopeChangeAction(day: day3, position: position)
            #expect(scopeErrorMessage {
                try badPosition.applying(to: log, now: sunday, calendar: calendar)
            } != nil)
            #expect(try scopeSnapshot(log) == baseline)
            #expect(log.override(on: day(3), calendar: calendar) == nil)
        }

        for invalid in ["2026-1-1", "2026-02-30"] {
            let badDay = scopeChangeAction(day: invalid, step: steps[1].name)
            #expect(scopeErrorMessage {
                try badDay.applying(to: log, now: sunday, calendar: calendar)
            } == "Choose a valid date in YYYY-MM-DD format.")
            #expect(try scopeSnapshot(log) == baseline)
        }

        let retained = try #require(log.override(on: day(2), calendar: calendar))
        #expect(retained.dayKey == existing.dayKey)
        #expect(retained.stepIndex == existing.stepIndex)
        #expect(retained.stepID == existing.stepID)
        #expect(log.overrides().count == 1)

        var completed = TrainingLog()
        scopeComplete(&completed, offset: 0)
        #expect(completed.hasCompletedWorkout(on: day(0), calendar: calendar))
        let completedBaseline = try scopeSnapshot(completed)
        let completedKey = DayKey.string(from: day(0), calendar: calendar)
        let completedAction = scopeChangeAction(day: completedKey, step: steps[1].name)
        #expect(scopeErrorMessage {
            try completedAction.applying(to: completed, now: sunday, calendar: calendar)
        } == "That day’s workout is already completed and cannot be changed.")
        #expect(try scopeSnapshot(completed) == completedBaseline)
        #expect(completed.override(on: day(0), calendar: calendar) == nil)
        #expect(completed.isValid)
    }

    @Test func coachScheduleScopeProgramSelectorMustMatchActiveProgram() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        let other = log.program.copy(named: "Other plan")
        log.saveProgram(other, on: sunday)
        #expect(log.programs.count == 2)
        #expect(log.program.name != "Other plan")
        let day1 = DayKey.string(from: day(1), calendar: calendar)
        let before = try scopeSnapshot(log)
        let programJSON = try scopeJSON(log.program)

        let mismatched = CoachAction(kind: .changeWorkout, program: "Other plan", step: steps[1].name, day: day1)
        let error = try #require(scopeErrorMessage {
            try mismatched.applying(to: log, now: sunday, calendar: calendar)
        })
        #expect(error.contains("Schedule overrides belong to the active program"))
        #expect(try scopeSnapshot(log) == before)
        #expect(log.override(on: day(1), calendar: calendar) == nil)

        let matching = CoachAction(kind: .changeWorkout, program: log.program.name, step: steps[1].name, day: day1)
        let (changed, result) = try matching.applying(to: log, now: sunday, calendar: calendar)
        #expect(result == "Scheduled \(steps[1].name) for \(day1).")
        #expect(changed.override(on: day(1), calendar: calendar)?.stepIndex == 1)
        #expect(changed.override(on: day(1), calendar: calendar)?.stepID == steps[1].id)
        #expect(changed.programs.count == 2)
        #expect(try scopeJSON(changed.program) == programJSON)
        #expect(changed.isValid)
    }

    @Test func coachScheduleScopeSequenceAppliesTwoOverridesAtomically() throws {
        let log = TrainingLog()
        let steps = log.program.steps
        let day1 = DayKey.string(from: day(1), calendar: calendar)
        let day2 = DayKey.string(from: day(2), calendar: calendar)
        let json = """
        {"actions":[
          {"kind":"changeWorkout","day":"\(day1)","step":"\(steps[1].name)"},
          {"kind":"changeWorkout","day":"\(day2)","step":"\(steps[2].name)"}
        ]}
        """
        let before = try scopeSnapshot(log)
        let message = scopeSequenceMessage(json, log: log, dayKey: DayKey.string(from: sunday, calendar: calendar))
        let sequence = try #require(message.pendingActionSequence)
        #expect(sequence.writes.count == 2)
        #expect(sequence.navigation == nil)

        let outcome = try sequence.applying(to: log, from: message, now: sunday, calendar: calendar)
        #expect(outcome.results.keys.sorted() == [0, 1])
        #expect(outcome.results[0] == "Scheduled \(steps[1].name) for \(day1).")
        #expect(outcome.results[1] == "Scheduled \(steps[2].name) for \(day2).")
        #expect(outcome.log.override(on: day(1), calendar: calendar)?.stepIndex == 1)
        #expect(outcome.log.override(on: day(1), calendar: calendar)?.stepID == steps[1].id)
        #expect(outcome.log.override(on: day(2), calendar: calendar)?.stepIndex == 2)
        #expect(outcome.log.override(on: day(2), calendar: calendar)?.stepID == steps[2].id)
        #expect(outcome.log.override(on: day(0), calendar: calendar) == nil)
        #expect(outcome.log.overrides().count == 2)
        #expect(outcome.log.isValid)
        #expect(try scopeSnapshot(log) == before)
    }

    @Test func coachScheduleScopeSequenceRejectsStaleProgramRevision() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        let day1 = DayKey.string(from: day(1), calendar: calendar)
        let day2 = DayKey.string(from: day(2), calendar: calendar)
        let json = """
        {"actions":[
          {"kind":"changeWorkout","day":"\(day1)","step":"\(steps[1].name)"},
          {"kind":"changeWorkout","day":"\(day2)","step":"\(steps[2].name)"}
        ]}
        """
        let message = scopeSequenceMessage(json, log: log, dayKey: DayKey.string(from: sunday, calendar: calendar))
        let sequence = try #require(message.pendingActionSequence)

        var edited = log.program
        edited.steps[0].note = "Changed after Coach prepared the actions."
        log.saveProgram(edited, on: day(1))
        let staleBaseline = try scopeSnapshot(log)

        let error = try #require(scopeErrorMessage {
            try sequence.applying(to: log, from: message, now: sunday, calendar: calendar)
        })
        #expect(error.contains("program has changed"))
        #expect(try scopeSnapshot(log) == staleBaseline)
        #expect(log.override(on: day(1), calendar: calendar) == nil)
        #expect(log.override(on: day(2), calendar: calendar) == nil)
        #expect(log.dayPlanOverrides == nil)
    }

    @Test func coachScheduleScopeDaylessSequenceRejectsAfterDateChanges() throws {
        let log = TrainingLog()
        let steps = log.program.steps
        let json = """
        {"actions":[
          {"kind":"changeWorkout","step":"\(steps[1].name)"},
          {"kind":"changeWorkout","step":"\(steps[2].name)"}
        ]}
        """
        let message = scopeSequenceMessage(json, log: log, dayKey: DayKey.string(from: sunday, calendar: calendar))
        let sequence = try #require(message.pendingActionSequence)
        let baseline = try scopeSnapshot(log)

        let error = try #require(scopeErrorMessage {
            try sequence.applying(to: log, from: message, now: day(1), calendar: calendar)
        })
        #expect(error.contains("date has changed"))
        #expect(try scopeSnapshot(log) == baseline)
        #expect(log.dayPlanOverrides == nil)
        #expect(log.override(on: day(1), calendar: calendar) == nil)
        #expect(log.override(on: day(0), calendar: calendar) == nil)
    }

    @Test func coachScheduleScopeDirectCommandsParseExactActions() throws {
        let cases: [(String, String, String?, Int?)] = [
            ("schedule Pull B for tomorrow", "2026-11-02", "Pull B", nil),
            ("schedule step 3 for 2026-12-24", "2026-12-24", nil, 3),
            ("change tomorrow's workout to Push A", "2026-11-02", "Push A", nil),
            ("please change 2026-12-24’s workout to Pull B", "2026-12-24", "Pull B", nil)
        ]
        for (input, expectedDay, expectedStep, expectedPosition) in cases {
            let workflow = try #require(CoachDirectCommand.workflow(input, today: sunday, calendar: calendar))
            #expect(workflow.writes.count == 1)
            #expect(workflow.navigation == nil)
            let action = try #require(workflow.writes.first)
            #expect(action.kind == .changeWorkout)
            #expect(action.day == expectedDay)
            #expect(action.step == expectedStep)
            #expect(action.position == expectedPosition)
            #expect(action.program == nil)
        }
    }

    @Test func coachScheduleScopeDirectCommandsAcceptSpellingVariants() throws {
        let cases: [(String, String, String)] = [
            ("change tomorrow's workout to Push A", "2026-11-02", "Push A"),
            ("change tomorrow’s workout to Push A", "2026-11-02", "Push A"),
            ("please change tomorrow's workout to Push A", "2026-11-02", "Push A"),
            ("set tomorrow's workout to Push A", "2026-11-02", "Push A"),
            ("please set tomorrow’s workout to Push A", "2026-11-02", "Push A"),
            ("change the 2026-12-24's workout to Pull B", "2026-12-24", "Pull B"),
            ("please change the 2026-12-24’s workout to Pull B", "2026-12-24", "Pull B"),
            ("set 2026-12-24's workout to Pull B", "2026-12-24", "Pull B"),
            ("change tomorrows workout to Push A", "2026-11-02", "Push A"),
            ("change 2026-12-24s workout to Pull B", "2026-12-24", "Pull B")
        ]
        for (input, expectedDay, expectedStep) in cases {
            let workflow = try #require(CoachDirectCommand.workflow(input, today: sunday, calendar: calendar))
            #expect(workflow.writes.count == 1)
            let action = try #require(workflow.writes.first)
            #expect(action.kind == .changeWorkout)
            #expect(action.day == expectedDay)
            #expect(action.step == expectedStep)
            #expect(action.position == nil)
        }
    }

    @Test func coachScheduleScopeDirectCommandsRejectInvalidAndAmbiguousText() throws {
        let rejected = [
            "change 2026-02-30's workout to Pull B",
            "schedule Pull B for 2026-02-30",
            "change 2026-1-1's workout to Pull B",
            "schedule Pull B for 2026-1-1",
            "change the workout to Pull B",
            "change tomorrow's workout",
            "change someday's workout to Pull B"
        ]
        for input in rejected {
            #expect(CoachDirectCommand.workflow(input, today: sunday, calendar: calendar) == nil)
        }
    }

    @Test func coachScheduleScopeDirectCommandsRespectActiveWorkoutState() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        log.advance(on: sunday, calendar: calendar)
        let active = try #require(log.active)
        let activeJSON = try scopeJSON(active)
        let programJSON = try scopeJSON(log.program)
        let baseline = try scopeSnapshot(log)

        let tomorrowWorkflow = try #require(CoachDirectCommand.workflow(
            "change tomorrow's workout to \(steps[5].name)", today: sunday, calendar: calendar))
        #expect(tomorrowWorkflow.writes.count == 1)
        let (changed, results) = try tomorrowWorkflow.applying(to: log, now: sunday, calendar: calendar)
        let tomorrowKey = DayKey.string(from: day(1), calendar: calendar)
        #expect(results == ["Scheduled \(steps[5].name) for \(tomorrowKey)."])
        #expect(changed.override(on: day(1), calendar: calendar)?.stepIndex == 5)
        #expect(changed.override(on: day(1), calendar: calendar)?.stepID == steps[5].id)
        #expect(changed.override(on: sunday, calendar: calendar) == nil)
        #expect(changed.active?.id == active.id)
        #expect(try scopeJSON(changed.active) == activeJSON)
        #expect(try scopeJSON(changed.program) == programJSON)
        #expect(changed.isValid)
        #expect(try scopeSnapshot(log) == baseline)

        let todayWorkflow = try #require(CoachDirectCommand.workflow(
            "change today's workout to \(steps[2].name)", today: sunday, calendar: calendar))
        #expect(todayWorkflow.writes.count == 1)
        let (todayChanged, todayResults) = try todayWorkflow.applying(to: log, now: sunday, calendar: calendar)
        #expect(todayResults.count == 1)
        #expect(todayChanged.active?.session.id == active.session.id)
        #expect(log.override(on: sunday, calendar: calendar) == nil)
        #expect(log.active?.id == active.id)
        #expect(try scopeJSON(log.active) == activeJSON)
    }

    @Test func coachScheduleScopeScheduleRowsMatchProjectionInNormalState() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        let day1 = DayKey.string(from: day(1), calendar: calendar)
        log = try scopeChangeAction(day: day1, step: steps[5].name)
            .applying(to: log, now: sunday, calendar: calendar).0
        let rows = try scopeScheduleRows(log, now: sunday)
        let expected = log.projectionPreview(today: sunday, calendar: calendar)
        #expect(rows.count == expected.count)
        #expect(rows.compactMap { $0["day"] as? String } == expected.map { DayKey.string(from: $0.date, calendar: calendar) })

        for (index, projected) in expected.enumerated() {
            let row = rows[index]
            let canChange = log.canChangeWorkout(on: projected.date, today: sunday, calendar: calendar)
            #expect(row["day"] as? String == DayKey.string(from: projected.date, calendar: calendar))
            #expect(row["canChange"] as? Bool == canChange)
            #expect(row["overridden"] as? Bool == projected.isOverridden)
            if canChange {
                #expect(row["changeBlockedReason"] == nil)
            } else {
                #expect(row["changeBlockedReason"] as? String == log.scheduleChangeIssue(on: projected.date, today: sunday, calendar: calendar))
            }
            switch projected.kind {
            case .closed:
                #expect(row["kind"] as? String == "closed")
                #expect(canChange == false)
                #expect(row["step"] == nil && row["stepID"] == nil && row["position"] == nil)
                #expect(row["changeBlockedReason"] as? String == "The gym is closed on that date. Choose another day.")
            case .extraRest:
                #expect(row["kind"] as? String == "extraRest")
            case .step(let stepIndex):
                let step = log.program.steps[stepIndex]
                #expect(row["kind"] as? String == (step.isRest ? "rest" : "workout"))
                #expect(row["step"] as? String == step.name)
                #expect(row["stepID"] as? String == step.id.uuidString)
                #expect(row["position"] as? Int == stepIndex + 1)
                #expect(row["overridden"] as? Bool == (log.override(on: projected.date, calendar: calendar) != nil))
            }
        }

        let tomorrow = try #require(scopeScheduleRow(rows, day: day(1)))
        #expect(tomorrow["overridden"] as? Bool == true)
        #expect(tomorrow["step"] as? String == steps[5].name)
        #expect(tomorrow["stepID"] as? String == steps[5].id.uuidString)
        #expect(tomorrow["position"] as? Int == 6)
        #expect(tomorrow["canChange"] as? Bool == true)
        #expect(tomorrow["changeBlockedReason"] == nil)

        let saturday = try #require(scopeScheduleRow(rows, day: day(6)))
        #expect(saturday["kind"] as? String == "closed")
        #expect(saturday["canChange"] as? Bool == false)
        #expect(saturday["changeBlockedReason"] as? String == "The gym is closed on that date. Choose another day.")
    }

    @Test func coachScheduleScopeScheduleRowsMatchProjectionDuringActiveWorkout() throws {
        var log = TrainingLog()
        let steps = log.program.steps
        let day1 = DayKey.string(from: day(1), calendar: calendar)
        log = try scopeChangeAction(day: day1, step: steps[5].name)
            .applying(to: log, now: sunday, calendar: calendar).0
        log.advance(on: sunday, calendar: calendar)
        let active = try #require(log.active)
        let rows = try scopeScheduleRows(log, now: sunday)
        let expected = log.projectionPreview(today: sunday, calendar: calendar)
        #expect(rows.count == expected.count)
        #expect(rows.compactMap { $0["day"] as? String } == expected.map { DayKey.string(from: $0.date, calendar: calendar) })

        for (index, projected) in expected.enumerated() {
            let row = rows[index]
            let canChange = log.canChangeWorkout(on: projected.date, today: sunday, calendar: calendar)
            #expect(row["day"] as? String == DayKey.string(from: projected.date, calendar: calendar))
            #expect(row["canChange"] as? Bool == canChange)
            #expect(row["overridden"] as? Bool == projected.isOverridden)
            if canChange {
                #expect(row["changeBlockedReason"] == nil)
            } else {
                #expect(row["changeBlockedReason"] as? String == log.scheduleChangeIssue(on: projected.date, today: sunday, calendar: calendar))
            }
            switch projected.kind {
            case .closed:
                #expect(row["kind"] as? String == "closed")
                #expect(canChange == false)
                #expect(row["step"] == nil && row["stepID"] == nil && row["position"] == nil)
                #expect(row["changeBlockedReason"] as? String == "The gym is closed on that date. Choose another day.")
            case .extraRest:
                #expect(row["kind"] as? String == "extraRest")
            case .step(let stepIndex):
                let step = log.program.steps[stepIndex]
                #expect(row["kind"] as? String == (step.isRest ? "rest" : "workout"))
                #expect(row["step"] as? String == step.name)
                #expect(row["stepID"] as? String == step.id.uuidString)
                #expect(row["position"] as? Int == stepIndex + 1)
                #expect(row["overridden"] as? Bool == (log.override(on: projected.date, calendar: calendar) != nil))
            }
        }

        let today = try #require(scopeScheduleRow(rows, day: sunday))
        #expect(today["kind"] as? String == "workout")
        #expect(today["step"] as? String == active.session.name)
        #expect(today["canChange"] as? Bool == false)
        #expect(today["changeBlockedReason"] as? String == "Today’s workout is active. Change a future day, or finish/discard the workout first.")

        let tomorrow = try #require(scopeScheduleRow(rows, day: day(1)))
        #expect(tomorrow["step"] as? String == steps[5].name)
        #expect(tomorrow["overridden"] as? Bool == true)
        #expect(tomorrow["canChange"] as? Bool == true)
        #expect(tomorrow["changeBlockedReason"] == nil)

        let saturday = try #require(scopeScheduleRow(rows, day: day(6)))
        #expect(saturday["kind"] as? String == "closed")
        #expect(saturday["canChange"] as? Bool == false)
        #expect(saturday["changeBlockedReason"] as? String == "The gym is closed on that date. Choose another day.")
    }

    @Test func coachScheduleScopeScheduleSharingControlsChangeFieldsAndProgramAccess() throws {
        let action = try #require(LocalCoachTools.decode(["kind": "getSchedule"]))
        var limited = TrainingLog()
        var privacy = CoachPrivacy()
        privacy.workouts = false
        limited.coachPrivacy = privacy
        let output = try CoachSchedule.read(action, log: limited, now: sunday, calendar: calendar)
        let object = try scopeJSONObject(output)
        let rows = try #require(object["days"] as? [[String: Any]])
        #expect(!rows.isEmpty)
        for row in rows {
            #expect(row["canChange"] == nil)
            #expect(row["changeBlockedReason"] == nil)
            #expect(row["day"] as? String != nil)
            #expect(row["overridden"] as? Bool != nil)
        }

        privacy.program = false
        limited.coachPrivacy = privacy
        #expect(scopeErrorMessage {
            try CoachSchedule.read(action, log: limited, now: sunday, calendar: calendar)
        } == "Program sharing is off in Coach settings.")

        privacy.workouts = true
        limited.coachPrivacy = privacy
        #expect(scopeErrorMessage {
            try CoachSchedule.read(action, log: limited, now: sunday, calendar: calendar)
        } == "Program sharing is off in Coach settings.")
    }
}
