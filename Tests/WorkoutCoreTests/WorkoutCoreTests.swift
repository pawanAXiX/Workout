import Foundation
import Testing
@testable import WorkoutCore

private let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
    return calendar
}()
private let sunday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: sunday)! }
private func complete(_ log: inout TrainingLog, offset: Int) {
    log.advance(on: day(offset), calendar: calendar)
    guard let lift = log.active?.session.exercises.first else { return }
    log.record(.init(reps: 8, weight: 20), for: lift.id, at: day(offset))
    log.finish(on: day(offset), calendar: calendar)
}

@Test func pdfFourWeekProjection() {
    let expected: [ProjectedDay] = [
        .step(0), .step(1), .step(2), .step(3), .step(4), .step(5), .closed,
        .step(6), .step(7), .step(0), .step(1), .step(2), .step(3), .closed,
        .step(5), .step(6), .step(7), .step(0), .step(1), .step(2), .closed,
        .step(3), .step(4), .step(5), .step(6), .step(7), .step(0), .closed
    ]
    var log = TrainingLog()
    #expect(log.project(from: sunday, calendar: calendar).map(\.kind) == expected)
    for (index, kind) in expected.enumerated() {
        log.reconcile(on: day(index), calendar: calendar)
        if case let .step(step) = kind { #expect(log.nextStep == step) }
        complete(&log, offset: index)
    }
    #expect(log.state.cycleCount == 3)
    #expect(log.history.filter { $0.session.isRest }.count == 2)
}

@Test func recoveryAndMissedDays() {
    var log = TrainingLog()
    log.extraRest(on: day(0), calendar: calendar)
    #expect(!log.canAdvance(on: day(0), calendar: calendar))
    #expect(log.canAdvance(on: day(1), calendar: calendar))
    #expect(log.nextStep == 0)
    for offset in [1, 2, 3, 5] { complete(&log, offset: offset) }
    #expect(log.scheduledStep(on: day(7), calendar: calendar) == 5)
    var program = log.program
    program.skipRestAfterClosedDay = false
    log.saveProgram(program)
    #expect(log.scheduledStep(on: day(7), calendar: calendar) == 4)
    #expect(log.scheduledStep(on: day(8), calendar: calendar) == 5)
    #expect(log.hasLongGap(on: day(20), calendar: calendar))
}

@Test func snapshotsProgressionAndWarmups() throws {
    var log = TrainingLog()
    log.advance(on: sunday, calendar: calendar)
    let exercise = try #require(log.active?.session.exercises[1])
    log.record(.init(reps: 8, weight: 10, isWarmup: true), for: exercise.id, at: sunday)
    #expect(log.active?.setCount == 0)
    for _ in 0..<exercise.sets {
        log.record(.init(reps: exercise.high, weight: 20, rir: 2), for: exercise.id, at: sunday)
    }
    log.finish(on: sunday, calendar: calendar)
    #expect(log.history.first?.volume == 600)
    let shared = log.program.steps[5].exercises[1]
    let suggestion = log.progression(for: shared, deload: false)
    #expect(suggestion.previous.count == 3)
    #expect(suggestion.targets.first?.weight == 20)
    #expect(log.progression(for: exercise, deload: false).targets.first?.weight == 22.5)
    #expect(log.records().count == 1)
    var edited = log.program
    edited.steps[0].exercises[1].name = "Different exercise"
    log.saveProgram(edited)
    #expect(log.history[0].session.exercises[1].name == "Incline Dumbbell Press")
    log.startDeload(on: day(1), calendar: calendar)
    log.advance(on: day(1), calendar: calendar)
    #expect(log.active?.isDeload == true)
    #expect(log.active?.session.exercises.first?.sets == 2)
    let data = try JSONEncoder().encode(log)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: data)
    #expect(restored.isValid)
}

@Test func swapAndProgramReorder() throws {
    var log = TrainingLog()
    complete(&log, offset: 0)
    log.advance(on: day(1), calendar: calendar)
    let before = try #require(log.active)
    let lift = try #require(before.session.exercises.first)
    let replacement = Exercise("Pull-Up", 3, 6, 10, compound: true)
    log.swap(lift.id, with: replacement, permanently: true)
    #expect(log.active?.session.exercises.first?.name == "Pull-Up")
    #expect(log.program.steps[1].exercises.first?.keys.contains(Exercise.key(lift.name)) == true)
    var edited = log.program
    edited.steps.swapAt(1, 3)
    log.saveProgram(edited)
    #expect(log.nextStep == 3)
    #expect(log.active?.session.id == before.session.id)
    log.record(.init(reps: 8, weight: nil, rir: 2), for: lift.id, at: day(1))
    log.finish(on: day(1), calendar: calendar)
    #expect(log.nextStep == 4)
}

@Test func freshDeviceAdoptsCloudProgress() {
    var existing = TrainingLog()
    complete(&existing, offset: 0)
    complete(&existing, offset: 1)
    let fresh = TrainingLog()
    let remote = fresh.mergingCloud(existing)
    #expect(remote.nextStep == 2)
    #expect(remote.history.count == 2)
    #expect(remote.program.steps[2].id == existing.program.steps[2].id)
    #expect(remote.isValid)
}

@Test func legacyUpgradeKeepsLogsAndDraft() throws {
    let workout = UUID()
    let draft = UUID()
    let payload: [String: Any] = [
        "history": [["id": workout.uuidString, "step": 0, "started": sunday.timeIntervalSinceReferenceDate,
                    "sets": ["Flat Barbell Bench Press": [["reps": 8, "weight": 22.5]]]]],
        "active": ["id": draft.uuidString, "step": 1, "started": day(1).timeIntervalSinceReferenceDate,
                   "sets": ["Lat Pulldown": [["reps": 10, "weight": 25]]]],
        "restDeadline": day(1).addingTimeInterval(150).timeIntervalSinceReferenceDate
    ]
    let upgraded = try TrainingLog.migrate(JSONSerialization.data(withJSONObject: payload), calendar: calendar)
    #expect(upgraded.history.first?.id == workout)
    #expect(upgraded.history.first?.setCount == 1)
    #expect(upgraded.active?.id == draft)
    #expect(upgraded.active?.setCount == 1)
    #expect(upgraded.nextStep == 1)
    #expect(upgraded.isValid)
}

@Test func consecutiveRestStepsAndRemovedDraftStep() throws {
    var program = Program(name: "Custom", steps: [
        TrainingPlan.sessions[0],
        TrainingSession(name: "First rest", focus: "Recovery", exercises: []),
        TrainingSession(name: "Second rest", focus: "Recovery", exercises: []),
        TrainingPlan.sessions[1],
    ])
    program.closedDays = []
    var log = TrainingLog(program: program)
    complete(&log, offset: 0)
    log.reconcile(on: day(3), calendar: calendar)
    #expect(log.nextStep == 3)
    #expect(log.history.filter { $0.session.isRest }.count == 2)
    log.advance(on: day(3), calendar: calendar)
    let lift = try #require(log.active?.session.exercises.first)
    program.steps.removeLast()
    log.saveProgram(program)
    let before = log.nextStep
    log.record(.init(reps: 8, weight: 15), for: lift.id, at: day(3))
    log.finish(on: day(3), calendar: calendar)
    #expect(log.nextStep == before)
    #expect(log.state.cycleCount == 0)
    #expect(log.history.last?.session.name == "Pull A")
}

@Test func bodyMetricsAndBackupRoundTrip() throws {
    var log = TrainingLog()
    log.logMetric(80.2, kind: .weight, on: sunday)
    log.logMetric(90.1, kind: .waist, on: sunday)
    log.logMetric(18, kind: .bodyFat, on: sunday)
    log.logMetric(125, kind: .bodyFat, on: sunday)
    #expect(log.metrics.count == 3)
    log.removeMetric(log.metrics[0].id)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(log))
    #expect(restored.isValid)
    #expect(restored.metrics.first?.record.isDeleted == true)
    #expect(restored.metrics.last?.value == 18)
}

@Test func v3SeedMatchesChangedPrescriptions() throws {
    let program = Program.builtIn
    #expect(program.planRevision == 3)
    #expect(program.steps.flatMap(\.exercises).count == 41)
    #expect(program.steps.map(\.setCount) == [16, 13, 18, 15, 0, 14, 16, 17])
    let row = try #require(program.steps[1].exercises.first { $0.name == "Seated Cable Row" })
    #expect(row.sets == 2 && row.low == 10 && row.high == 12)
    #expect(program.steps[3].exercises.filter {
        ["Preacher Curl Machine", "Close-Grip Bench Press", "Rope Triceps Pushdown"].contains($0.name)
    }.allSatisfy { $0.sets == 2 })
    #expect(!program.steps[5].exercises.contains { $0.name == "Reverse Pec Deck" })
    #expect(program.steps[6].exercises.contains { $0.name == "Reverse Pec Deck" && $0.sets == 3 })
    let rdl = try #require(program.steps[7].exercises.first)
    #expect(rdl.name == "Romanian Deadlift" && rdl.target == "3 × 8–10")
}

@Test func v3UpgradePreservesExistingDraftHistoryAndCustomizations() throws {
    var oldPlan = Program.builtIn
    oldPlan.steps = TrainingPlan.previousSessions
    oldPlan.planRevision = nil
    oldPlan.steps[3].exercises[1].sets = 4
    oldPlan.closedDays = [4, 7]
    let custom = oldPlan.copy(named: "My own program")
    var log = TrainingLog(program: oldPlan)
    log.saveProgram(custom)
    complete(&log, offset: 0)
    log.advance(on: day(1), calendar: calendar)
    let archived = try #require(log.active)
    let data = try JSONEncoder().encode(log)
    log = try JSONDecoder().decode(TrainingLog.self, from: data)
    let migrated = log.updateBuiltInPlan(on: day(1))
    let repeated = log.updateBuiltInPlan(on: day(1))
    #expect(migrated)
    #expect(!repeated)
    #expect(log.program.steps[1].exercises[2].sets == 2)
    #expect(log.active?.session.exercises[2].sets == 3)
    #expect(log.active?.id == archived.id)
    #expect(log.history.count == 1)
    #expect(log.nextStep == 1)
    #expect(log.program.steps[3].exercises[1].sets == 4)
    #expect(log.program.closedDays == [4, 7])
    #expect(log.programs.first { $0.id == custom.id }?.steps[1].exercises[2].sets == 3)
    #expect(log.isValid)
}

@Test func measurementFormParsesAndSavesTogether() throws {
    #expect(BodyMetricKind.weight.parse(" 73,4 ") == 73.4)
    #expect(BodyMetricKind.waist.parse("८५.६") == 85.6)
    #expect(BodyMetricKind.bodyFat.parse("٢١٫٥", locale: Locale(identifier: "ar")) == 21.5)
    #expect(BodyMetricKind.bodyFat.parse("100.5") == nil)
    #expect(BodyMetricKind.waist.parse("85,6.1") == nil)

    var log = TrainingLog()
    let saved = log.saveMeasurements([.weight: 73.4, .waist: 85.6, .bodyFat: 21.5], on: sunday, calendar: calendar)
    #expect(saved)
    let id = try #require(log.metrics.first { $0.kind == .weight }?.id)
    let invalid = log.saveMeasurements([.weight: 90, .bodyFat: 101], on: sunday, calendar: calendar)
    #expect(!invalid)
    #expect(log.metrics.first { $0.kind == .weight }?.value == 73.4)
    let updated = log.saveMeasurements([.weight: 73.6], on: sunday, calendar: calendar)
    #expect(updated)
    #expect(log.metrics.count == 3)
    #expect(log.metrics.first { $0.kind == .weight }?.id == id)
    #expect(log.metrics.first { $0.kind == .weight }?.value == 73.6)
    let data = try JSONEncoder().encode(log)
    #expect(try JSONDecoder().decode(TrainingLog.self, from: data).metrics.count == 3)
}

@Test func optionalCoreAndRecoveryCheckIn() throws {
    var log = TrainingLog()
    for offset in 0...2 {
        log.advance(on: day(offset), calendar: calendar)
        let lift = try #require(log.active?.session.exercises.first)
        let core = try #require(TrainingPlan.optionalCore.first)
        let original = log.active?.session.setCount
        log.record(.init(reps: 8, weight: 20), for: lift.id, at: day(offset))
        log.addCore(core)
        #expect(log.active?.session.setCount == original)
        #expect(log.active?.session.exercises.contains { $0.id == core.id } == (offset < 2))
        log.record(.init(reps: 12, weight: nil), for: core.id, at: day(offset))
        #expect(log.active?.requiredSetsLogged == 1)
        log.noteRecovery(energy: 4, soreness: 2)
        log.finish(on: day(offset), calendar: calendar)
        #expect(log.history.last?.energy == 4)
    }
    #expect(log.coreSessionsInCycle == 2)
}

@Test func testRestoreV30Backup() throws {
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/backup-v3.0.json")
    let log = try JSONDecoder().decode(TrainingLog.self, from: Data(contentsOf: fixture))
    #expect(log.isValid)
    #expect(log.history.count == 5)
    #expect(log.history.reduce(0) { $0 + $1.setCount } == 12)
    #expect(log.metrics.count == 3)
    #expect(log.programs.count == 2)
    #expect(log.history.filter { $0.session.isRest }.count == 1)
}

@Test func projectionSettingsBackupRoundTrip() throws {
    var log = TrainingLog()
    log.setProjection(date: day(7), fromFirst: true, today: sunday, calendar: calendar)
    let restored = try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(log))
    #expect(restored.settings?.projectionStartDayKey == "2026-11-08")
    #expect(restored.settings?.fromFirst == true)
    #expect(Array(restored.projection(today: sunday, calendar: calendar).prefix(3)).map(\.kind) == [.step(0), .step(1), .step(2)])
    #expect(restored.projection(today: day(8), calendar: calendar).first?.date == calendar.startOfDay(for: day(8)))
    #expect(DayKey.date(from: "2026-02-30", calendar: calendar) == nil)
    log.setProjection(date: nil, fromFirst: false, today: sunday, calendar: calendar)
    #expect(log.settings?.projectionStartDayKey == nil)
    #expect(log.settings?.projectionStartMode == "current")
}
